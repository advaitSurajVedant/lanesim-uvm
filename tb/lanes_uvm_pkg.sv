// lanes_uvm_pkg: a UVM environment that runs 64 tests at once on a LaneSim tile.
//
// Each lane of the tile runs its own test: a lane_stim object picks that lane's inputs every
// simulated cycle. The same inputs also drive 64 copies of the original RTL in this simulator
// (ref_lanes), and the scoreboard checks, lane by lane and cycle by cycle:
//   1. the tile's outputs equal the reference RTL's outputs  -> the tile and compiler are right
//   2. every output named fail* is 0                          -> the design's own checks hold
//
//            +-----------+   cycle_item   +--------------+   host port   +-----------------+
//   test --> | batch_seq | -------------> | lanes_driver | ------------> | tile (v1 or v0) |
//            +-----------+   (64 lanes)   +--------------+               +-----------------+
//                                                |  same inputs                  | tile_monitor
//                                                v                               v
//                                         +-------------+  ref_monitor   +------------------+
//                                         |  ref_lanes  | -------------> | lanes_scoreboard |
//                                         | (64 x RTL)  |                +------------------+
//                                         +-------------+
//
// Nothing here knows about the accumulator: design-specific stimulus and tests live in their own
// package (tb/acc_tests_pkg.sv), and the row map comes from the compiler (design_map_pkg).
package lanes_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import lanesim_pkg::*;
  import design_map_pkg::*;

  localparam int LANES = DEFAULT_LANES;

  typedef bit [N_IN-1:0]  in_vec_t;
  typedef bit [N_OUT-1:0] out_vec_t;

  // ==========================================================================================
  // lane_stim: the stimulus of one test in one lane. next() is called once per simulated cycle.
  // ==========================================================================================
  virtual class lane_stim extends uvm_object;
    string       kind = "";     // short name for reports, e.g. "overflow"
    int unsigned seed = 1;      // per-lane seed; never 0

    function new(string name = "lane_stim");
      super.new(name);
    endfunction

    pure virtual function in_vec_t next(int unsigned cycle);

    // xorshift32: a tiny random generator, so every lane replays identically on any simulator.
    function int unsigned rand32();
      seed ^= seed << 13;
      seed ^= seed >> 17;
      seed ^= seed << 5;
      return seed;
    endfunction

    function bit chance(int unsigned percent);
      return (rand32() % 100) < percent;
    endfunction
  endclass

  // ==========================================================================================
  // Transactions
  // ==========================================================================================
  // One simulated clock cycle of inputs, for every lane.
  class cycle_item extends uvm_sequence_item;
    `uvm_object_utils(cycle_item)
    int unsigned cycle;
    in_vec_t     in_vec [LANES];

    function new(string name = "cycle_item");
      super.new(name);
    endfunction
  endclass

  // What one side (tile or reference) showed in one simulated cycle, for every lane.
  class cycle_result extends uvm_object;
    `uvm_object_utils(cycle_result)
    int unsigned cycle;
    in_vec_t     in_vec  [LANES];
    out_vec_t    out_vec [LANES];
    out_vec_t    known   [LANES];  // 0 where the reference value was X (4-state simulators)

    function new(string name = "cycle_result");
      super.new(name);
    endfunction
  endclass

  // ==========================================================================================
  // Configuration
  // ==========================================================================================
  class lanes_cfg extends uvm_object;
    `uvm_object_utils(lanes_cfg)
    virtual lanesim_if   tile_vif;
    virtual ref_lanes_if ref_vif;
    string               prog_file = "build/acc/prog.hex";

    function new(string name = "lanes_cfg");
      super.new(name);
    endfunction
  endclass

  typedef uvm_sequencer #(cycle_item) lanes_sequencer;

  // ==========================================================================================
  // Sequence: ask every lane's stimulus for its next inputs, once per simulated cycle
  // ==========================================================================================
  class batch_seq extends uvm_sequence #(cycle_item);
    `uvm_object_utils(batch_seq)
    lane_stim    stims [LANES];
    int unsigned n_cycles = 100;

    function new(string name = "batch_seq");
      super.new(name);
    endfunction

    task body();
      for (int unsigned c = 0; c < n_cycles; c++) begin
        cycle_item it = cycle_item::type_id::create($sformatf("cycle_%0d", c));
        start_item(it);
        it.cycle = c;
        for (int i = 0; i < LANES; i++) it.in_vec[i] = stims[i].next(c);
        finish_item(it);
      end
    endtask
  endclass

  // ==========================================================================================
  // Driver: loads the program once, then for each cycle_item drives the tile and the reference
  // ==========================================================================================
  class lanes_driver extends uvm_driver #(cycle_item);
    `uvm_component_utils(lanes_driver)
    lanes_cfg            cfg;
    virtual lanesim_if   t;
    virtual ref_lanes_if r;

    // Tile clocks spent per simulated cycle: running the program, and in total with host I/O.
    longint unsigned run_clocks = 0, all_clocks = 0, n_cycles = 0;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      if (!uvm_config_db #(lanes_cfg)::get(this, "", "cfg", cfg))
        `uvm_fatal("NOCFG", "lanes_cfg not set")
      t = cfg.tile_vif;
      r = cfg.ref_vif;
    endfunction

    function void report_phase(uvm_phase phase);
      if (n_cycles == 0) return;
      `uvm_info("CLOCKS", $sformatf("tile clocks per simulated cycle: %0.1f running the program, %0.1f with host I/O",
                                    real'(run_clocks) / n_cycles, real'(all_clocks) / n_cycles), UVM_NONE)
    endfunction

    task run_phase(uvm_phase phase);
      t.prog_we   <= 1'b0;
      t.row_we    <= 1'b0;
      t.row_re    <= 1'b0;
      t.start     <= 1'b0;
      t.out_re    <= 1'b0;
      t.cycle_end <= 1'b0;
      r.ref_clk   <= 1'b0;
      r.sample    <= 1'b0;
      wait (t.rst_n === 1'b1);
      load_program();
      forever begin
        cycle_item it;
        seq_item_port.get_next_item(it);
        drive_cycle(it);
        seq_item_port.item_done();
      end
    endtask

    task write_row(logic [10:0] f, logic [LANES-1:0] value);
      @(negedge t.clk);
      t.row_we    <= 1'b1;
      t.row_addr  <= f;
      t.row_wdata <= value;
      @(negedge t.clk);
      t.row_we    <= 1'b0;
    endtask

    // Program, constant rows, and every flip-flop's starting value (both banks).
    task load_program();
      logic [79:0] words [1024];
      $readmemh(cfg.prog_file, words, 0, N_INSTR - 1);
      for (int i = 0; i < N_INSTR; i++) begin
        @(negedge t.clk);
        t.prog_we    <= 1'b1;
        t.prog_addr  <= 10'(i);
        t.prog_wdata <= words[i][IW-1:0];
      end
      @(negedge t.clk);
      t.prog_we <= 1'b0;
      for (int k = 0; k < N_INIT; k++) write_row(INIT_FIELD[k], INIT_VALUE[k] ? '1 : '0);
      `uvm_info("LOAD", $sformatf("%s: %0d instructions from %s, %0d rows initialised",
                                  DESIGN_TOP, N_INSTR, cfg.prog_file, N_INIT), UVM_LOW)
    endtask

    // One simulated clock cycle for all 64 lanes.
    task drive_cycle(cycle_item it);
      longint unsigned t0 = 0, t_start = 0;
      @(negedge t.clk);
      t0 = clocks_now();
      // The reference RTL copies get the same inputs, lane by lane.
      for (int i = 0; i < LANES; i++) r.in_vec[i] <= it.in_vec[i];

      // The tile gets them transposed: one row per input bit, bit i of the row = lane i.
      for (int k = 0; k < N_IN; k++) begin
        logic [LANES-1:0] row;
        for (int i = 0; i < LANES; i++) row[i] = it.in_vec[i][k];
        write_row(IN_FIELD[k], row);
      end

      // Run the program once.
      @(negedge t.clk) t.start <= 1'b1;
      t_start = clocks_now();
      @(negedge t.clk) t.start <= 1'b0;
      do @(negedge t.clk); while (t.done !== 1'b1);
      run_clocks += clocks_now() - t_start;

      // Read the output rows, one per clock. Each answer comes back 2 clocks later with
      // row_rvalid; the monitor pairs it with the out_idx it saw go out.
      for (int k = 0; k < N_OUT; k++) begin
        @(negedge t.clk);
        t.row_addr <= OUT_FIELD[k];
        t.row_re   <= 1'b1;
        t.out_re   <= 1'b1;
        t.out_idx  <= 16'(k);
      end
      @(negedge t.clk);
      t.row_re    <= 1'b0;
      t.out_re    <= 1'b0;
      repeat (2) @(negedge t.clk);              // the last answers are in
      t.cycle_end <= 1'b1;
      all_clocks += clocks_now() - t0;
      n_cycles++;
      r.sample    <= 1'b1;     // reference outputs have settled; sample before its clock edge
      @(negedge t.clk);
      t.cycle_end <= 1'b0;
      r.sample    <= 1'b0;
      r.ref_clk   <= 1'b1;     // the clock edge for the 64 reference copies
      @(negedge t.clk);
      r.ref_clk   <= 1'b0;
    endtask

    // Tile clocks since time 0 (the clock period is 10 time units).
    function longint unsigned clocks_now();
      return $time / 10;
    endfunction
  endclass

  // ==========================================================================================
  // Monitors: passive, they only watch the interfaces
  // ==========================================================================================
  class tile_monitor extends uvm_monitor;
    `uvm_component_utils(tile_monitor)
    uvm_analysis_port #(cycle_result) ap;
    virtual lanesim_if t;

    function new(string name, uvm_component parent);
      super.new(name, parent);
      ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
      lanes_cfg cfg;
      if (!uvm_config_db #(lanes_cfg)::get(this, "", "cfg", cfg))
        `uvm_fatal("NOCFG", "lanes_cfg not set")
      t = cfg.tile_vif;
    endfunction

    task run_phase(uvm_phase phase);
      int unsigned n = 0;
      int unsigned asked[$];                    // output bits requested, waiting for row_rvalid
      cycle_result res = cycle_result::type_id::create("tile_result");
      forever begin
        @(posedge t.clk);
        if (t.row_rvalid === 1'b1) begin
          if (asked.size() == 0) `uvm_error("MON", "row_rvalid with no output read outstanding")
          else begin
            int unsigned k = asked.pop_front();
            for (int i = 0; i < LANES; i++) begin
              res.out_vec[i][k] = t.row_rdata[i];
              res.known[i][k]   = 1'b1;
            end
          end
        end
        if (t.out_re === 1'b1) asked.push_back(t.out_idx);
        if (t.cycle_end === 1'b1) begin
          res.cycle = n++;
          ap.write(res);
          res = cycle_result::type_id::create("tile_result");
        end
      end
    endtask
  endclass

  class ref_monitor extends uvm_monitor;
    `uvm_component_utils(ref_monitor)
    uvm_analysis_port #(cycle_result) ap;
    virtual ref_lanes_if r;

    function new(string name, uvm_component parent);
      super.new(name, parent);
      ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
      lanes_cfg cfg;
      if (!uvm_config_db #(lanes_cfg)::get(this, "", "cfg", cfg))
        `uvm_fatal("NOCFG", "lanes_cfg not set")
      r = cfg.ref_vif;
    endfunction

    task run_phase(uvm_phase phase);
      int unsigned n = 0;
      forever begin
        @(posedge r.clk);
        if (r.sample === 1'b1) begin
          cycle_result res = cycle_result::type_id::create("ref_result");
          res.cycle = n++;
          for (int i = 0; i < LANES; i++) begin
            logic [N_OUT-1:0] v;
            v = r.out_vec[i];
            res.in_vec[i] = r.in_vec[i];
            for (int k = 0; k < N_OUT; k++) begin
              res.known[i][k]   = !$isunknown(v[k]);
              res.out_vec[i][k] = (v[k] === 1'b1);
            end
          end
          ap.write(res);
        end
      end
    endtask
  endclass

  // ==========================================================================================
  // Scoreboard: tile vs reference, and the design's own fail* checks, lane by lane
  // ==========================================================================================
  class lanes_scoreboard extends uvm_component;
    `uvm_component_utils(lanes_scoreboard)
    uvm_tlm_analysis_fifo #(cycle_result) tile_fifo;
    uvm_tlm_analysis_fifo #(cycle_result) ref_fifo;

    lane_stim    stims [LANES];        // set by the test: names lanes in the report
    int unsigned mismatches [LANES];   // tile != reference RTL
    int unsigned check_fails [LANES];  // a fail* output was 1
    int unsigned first_bad_cycle [LANES];   // 1 + the first cycle that went wrong; 0 = none
    int unsigned cycles_checked = 0;
    int unsigned bits_compared = 0;
    int unsigned bits_unknown = 0;
    int unsigned max_messages = 20;
    int unsigned messages = 0;

    function new(string name, uvm_component parent);
      super.new(name, parent);
      tile_fifo = new("tile_fifo", this);
      ref_fifo  = new("ref_fifo", this);
    endfunction

    function string lane_kind(int i);
      return (stims[i] == null) ? "?" : stims[i].kind;
    endfunction

    task run_phase(uvm_phase phase);
      cycle_result tr, rr;
      forever begin
        tile_fifo.get(tr);
        ref_fifo.get(rr);
        compare(tr, rr);
      end
    endtask

    function void compare(cycle_result tr, cycle_result rr);
      cycles_checked++;
      for (int i = 0; i < LANES; i++) begin
        bit lane_bad = 1'b0;
        for (int k = 0; k < N_OUT; k++) begin
          if (!rr.known[i][k]) begin
            bits_unknown++;
            continue;
          end
          bits_compared++;
          if (tr.out_vec[i][k] != rr.out_vec[i][k]) begin
            mismatches[i]++;
            lane_bad = 1'b1;
            if (messages++ < max_messages)
              `uvm_error("MISMATCH", $sformatf(
                "cycle %0d lane %0d (%s): %s is %0b on the tile but %0b in the reference RTL",
                tr.cycle, i, lane_kind(i), out_bit_name(k), tr.out_vec[i][k], rr.out_vec[i][k]))
          end
          if (out_bit_is_check(k) && tr.out_vec[i][k]) begin
            check_fails[i]++;
            lane_bad = 1'b1;
            if (messages++ < max_messages)
              `uvm_error("CHECK", $sformatf(
                "cycle %0d lane %0d (%s): %s = 1, a check inside the design failed",
                tr.cycle, i, lane_kind(i), out_bit_name(k)))
          end
        end
        if (lane_bad && first_bad_cycle[i] == 0) first_bad_cycle[i] = tr.cycle + 1;
      end
    endfunction

    function void report_phase(uvm_phase phase);
      int unsigned passed = 0;
      string failed_lanes = "";
      for (int i = 0; i < LANES; i++) begin
        if (mismatches[i] == 0 && check_fails[i] == 0) passed++;
        else failed_lanes = {failed_lanes, $sformatf(" %0d(%s@%0d)", i, lane_kind(i),
                                                     first_bad_cycle[i] - 1)};
      end
      `uvm_info("SCOREBOARD", $sformatf({"\n",
        "  design            %s\n",
        "  simulated cycles  %0d, on %0d lanes at once\n",
        "  bits compared     %0d tile vs reference RTL (%0d skipped: X in the reference)\n",
        "  mismatches        %0d   <- tile or compiler bugs\n",
        "  check failures    %0d   <- bugs in the design, caught by its fail* outputs\n",
        "  lanes passed      %0d / %0d%s"},
        DESIGN_TOP, cycles_checked, LANES, bits_compared, bits_unknown,
        sum(mismatches), sum(check_fails), passed, LANES,
        failed_lanes == "" ? "" :
          {"\n  failing lanes     lane(lane test@first bad cycle):", failed_lanes}), UVM_NONE)
      if (cycles_checked == 0) `uvm_error("SCOREBOARD", "no cycles were checked")
    endfunction

    function int unsigned sum(int unsigned a [LANES]);
      int unsigned s = 0;
      for (int i = 0; i < LANES; i++) s += a[i];
      return s;
    endfunction
  endclass

  // ==========================================================================================
  // Environment
  // ==========================================================================================
  class lanes_env extends uvm_env;
    `uvm_component_utils(lanes_env)
    lanes_sequencer  sqr;
    lanes_driver     drv;
    tile_monitor     tmon;
    ref_monitor      rmon;
    lanes_scoreboard sb;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      sqr  = lanes_sequencer::type_id::create("sqr", this);
      drv  = lanes_driver::type_id::create("drv", this);
      tmon = tile_monitor::type_id::create("tmon", this);
      rmon = ref_monitor::type_id::create("rmon", this);
      sb   = lanes_scoreboard::type_id::create("sb", this);
    endfunction

    function void connect_phase(uvm_phase phase);
      drv.seq_item_port.connect(sqr.seq_item_export);
      tmon.ap.connect(sb.tile_fifo.analysis_export);
      rmon.ap.connect(sb.ref_fifo.analysis_export);
    endfunction
  endclass

  // ==========================================================================================
  // UVM checks component names with a regular expression, which needs DPI. Built with
  // UVM_NO_DPI (as Verilator needs), it warns about every name instead, so tb_top turns it off.
  // ==========================================================================================
  class skip_name_check extends uvm_visitor #(uvm_component);
    function new(string name = "skip_name_check");
      super.new(name);
    endfunction
    virtual function void visit(uvm_component node);
    endfunction
  endclass

  // ==========================================================================================
  // Base test: a design's tests extend this and say which stimulus each lane runs
  // ==========================================================================================
  class lanes_base_test extends uvm_test;
    `uvm_component_utils(lanes_base_test)
    lanes_env    env;
    lane_stim    stims [LANES];
    int unsigned n_cycles = 200;
    int unsigned seed = 1;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    // Override: return the stimulus for one lane.
    virtual function lane_stim make_stim(int lane);
      `uvm_fatal("NOSTIM", "this test does not say what each lane runs")
      return null;
    endfunction

    function void build_phase(uvm_phase phase);
      int unsigned v;
      env = lanes_env::type_id::create("env", this);
      if ($value$plusargs("CYCLES=%d", v)) n_cycles = v;
      if ($value$plusargs("SEED=%d", v)) seed = v;
    endfunction

    task run_phase(uvm_phase phase);
      batch_seq seq = batch_seq::type_id::create("seq");
      phase.raise_objection(this);
      for (int i = 0; i < LANES; i++) begin
        stims[i] = make_stim(i);
        stims[i].seed = seed * 1000003 + i * 7919 + 1;   // every lane different, never 0
        if (stims[i].seed == 0) stims[i].seed = 1;
      end
      env.sb.stims = stims;
      seq.stims    = stims;
      seq.n_cycles = n_cycles;
      `uvm_info("TEST", $sformatf("%s: %0d lanes x %0d cycles, seed %0d, lanes run: %s",
                                  get_type_name(), LANES, n_cycles, seed, lane_summary()), UVM_LOW)
      seq.start(env.sqr);
      #100;                      // let the last results reach the scoreboard
      phase.drop_objection(this);
    endtask

    // "random x8, overflow x8, ..." for the log
    function string lane_summary();
      int    count [string];
      string order [$];
      string s = "";
      for (int i = 0; i < LANES; i++) begin
        if (!count.exists(stims[i].kind)) begin
          count[stims[i].kind] = 0;
          order.push_back(stims[i].kind);
        end
        count[stims[i].kind]++;
      end
      foreach (order[k]) s = {s, (k == 0) ? "" : ", ", $sformatf("%s x%0d", order[k], count[order[k]])};
      return s;
    endfunction
  endclass

endpackage
