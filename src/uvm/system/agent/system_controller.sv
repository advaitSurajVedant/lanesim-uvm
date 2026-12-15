// Controller: the stand-in for a main controller CPU. It takes design-level work from its
// sequencer (system_cycle_item) and turns it into hostlink commands, which it sends as command
// sequences on the hostlink command agent's sequencer. It turns the results that the result
// monitor saw back into design-level results.
//
//   SYS_LOAD   LOAD every program word, first flip-flop row, exchange entry (in its load word,
//              design_xchg_word) and the table length,
//              then WRITE every starting row
//   SYS_CYCLE  WRITE every input row, one RUN of N, READ every output row. The rows of the READs
//              become one cycle_result for the design-level scoreboard. The reference gets the
//              same inputs for N clocks and is sampled before the N-th
//   SYS_CMDS   the commands as given (directed tests)
//   SYS_RESET  pulse rst_n with nothing in flight, during a RUN, or with READs in flight
//   SYS_DRAIN  wait until every result is back
//
// The controller does not wait for results before it sends the next commands: they come back in
// command order, and a queue of expectations (system_expect) says what each one is. It keeps a
// small model of what its commands did to the cluster, from the specifications alone: simulated
// cycles since reset, the sticky error, each tile's first flip-flop row, the bank (cycles mod 2),
// the value of every scratch row it wrote, and every program word it loaded (a reset keeps them).
// From it, it predicts the result of every RUN and of every READ of a scratch row or of a tile at
// or above TILES, and sends each such check to the scoreboard (system_link_item). A tile whose
// program breaks a rule of the tile before its EDGE (an unknown opcode, a LUT source outside its
// memory bank: src/components/tile/README.md, Errors) raises error in the first cycle it runs, so
// that RUN stops after it with error = 1. The tiles that must have raised error go to the
// scoreboard as rst_n falls and at the end. Scratch rows are rows at or above SCRATCH_LO, which the
// design never uses.
class system_controller extends uvm_driver #(cycle_item);
  `uvm_component_utils(system_controller)
  uvm_analysis_port #(cycle_result)     ap;        // output rows of one simulated cycle
  uvm_analysis_port #(system_link_item) link_ap;   // every result checked at the link level
  uvm_tlm_analysis_fifo #(hostlink_obs) rsp_fifo;  // results, from the hostlink's result monitor
  hostlink_cmd_sequencer cmd_sqr;                  // set by the environment
  system_cfg             cfg;
  hostlink_cfg           hcfg;
  lanes_cfg              lcfg;
  virtual hostlink_if    v;
  virtual ref_lanes_if   r;

  localparam int SCRATCH_LO = ROWS / 2;            // rows from here up are the controller's (512 at AW = 10)
  localparam int XCHG_DEPTH = cluster_pkg::DEFAULT_XCHG_DEPTH;  // the system's default

  // the compiled design, read from +PROG=<folder>
  logic [IW-1:0] prog [TILES][$];
  logic [XW-1:0] xchg [$];

  // the model of the cluster
  int unsigned   runs;                             // simulated cycles since reset
  bit            err;
  logic [AW-1:0] ff_base [MAX_TILES];
  logic [63:0]   scratch [int];                    // tile * ROWS + physical row
  logic [IW-1:0] pmem [MAX_TILES][int];            // program words loaded; a reset keeps them
  bit            pmem_new = 1'b1;                  // a program word changed since bad was computed
  logic [MAX_TILES-1:0] bad;                       // tiles whose program breaks a rule before EDGE
  logic [MAX_TILES-1:0] terr;                            // tiles that must have raised error since reset

  system_expect  exp_q [$];
  mailbox #(system_ref_job) ref_mb = new();
  int unsigned   ref_left = 0;                     // jobs the reference has not finished
  int unsigned   n_compared = 0;                   // cycle_results handed to the scoreboard
  int unsigned   cycles_sent = 0;                  // SYS_CYCLE items done
  longint unsigned progress = 0;                   // commands sent and results taken; the watchdog reads it

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap       = new("ap", this);
    link_ap  = new("link_ap", this);
    rsp_fifo = new("rsp_fifo", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(system_cfg)::get(this, "", "scfg", cfg))  `uvm_fatal("NOCFG", "system_cfg not set")
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", hcfg)) `uvm_fatal("NOCFG", "hostlink_cfg not set")
    if (!uvm_config_db #(lanes_cfg)::get(this, "", "cfg", lcfg))    `uvm_fatal("NOCFG", "lanes_cfg not set")
    v = hcfg.vif;
    r = lcfg.ref_vif;
    // Scratch rows must be rows the design never uses.
    for (int i = 0; i < N_INIT; i++)  check_low(INIT_FIELD[i]);
    for (int i = 0; i < N_OUT; i++)   check_low(OUT_FIELD[i]);
    for (int i = 0; i < N_IN_WR; i++) check_low(IN_WR_FIELD[i]);
  endfunction

  function void check_low(logic [RW-1:0] f);
    if (int'(f[AW-1:0]) >= SCRATCH_LO)
      `uvm_fatal("SCRATCH", $sformatf("the design uses row %0d; scratch rows start at %0d", f[AW-1:0], SCRATCH_LO))
  endfunction

  function void start_of_simulation_phase(uvm_phase phase);
    // prog.hex and xchg.hex hold a word in whole bytes a line (the compiler's README): an instruction
    // in 8 * ceil(IW / 8) bits (80 at AW = 10), an entry in 8 * ceil(XW / 8) (32 at AW = 10).
    logic [8 * ((IW + 7) / 8) - 1:0] words [1 << LAW];   // a load address reaches 2^LAW
    logic [8 * ((XW + 7) / 8) - 1:0] entries [1 << LAW]; // the entry in the low XW bits
    for (int k = 0; k < TILES; k++) begin
      $readmemh($sformatf("%s/tile%0d/prog.hex", lcfg.prog_file, k), words, 0, N_INSTR[k] - 1);
      for (int i = 0; i < N_INSTR[k]; i++) prog[k].push_back(words[i][IW-1:0]);
    end
    if (N_XCHG > 0) $readmemh($sformatf("%s/xchg.hex", lcfg.prog_file), entries, 0, N_XCHG - 1);
    for (int i = 0; i < N_XCHG; i++) xchg.push_back(entries[i][XW-1:0]);
  endfunction

  // ---- The model ---------------------------------------------------------------------------
  function void model_reset();
    runs = 0;
    err  = 1'b0;
    terr = '0;
    foreach (ff_base[k]) ff_base[k] = '0;
    scratch.delete();         // a reset in the middle of an access may leave a row changed
  endfunction

  // The physical row a row field names on tile t now (src/components/tile/README.md, the bank bit).
  function int phys(int t, logic [RW-1:0] f);
    logic [AW-1:0] a    = f[AW-1:0];
    logic          flip = (a >= ff_base[t]) && ((runs[0] ^ f[AW]) == 1'b1);
    return t * ROWS + int'({a[AW-1:1], a[0] ^ flip});
  endfunction

  // An instruction that breaks a rule of the tile: an unknown opcode, or a LUT with a source
  // outside its memory bank (source k must be in memory bank k = addr[2:1]). The read-after-write
  // distance is not modelled: the compiler keeps it, and the directed tests do not break it.
  static function bit breaks_rule(logic [IW-1:0] w);
    instr_t i = instr_t'(w);
    if (!(i.op inside {OP_NOP, OP_LUT, OP_EDGE})) return 1'b1;
    if (i.op != OP_LUT) return 1'b0;
    return i.src0.addr[2:1] != 2'd0 || i.src1.addr[2:1] != 2'd1 ||
           i.src2.addr[2:1] != 2'd2 || i.src3.addr[2:1] != 2'd3;
  endfunction

  // The tiles whose program, from address 0 to its first EDGE, breaks a rule. A word never loaded
  // ends the walk (the design's programs end with EDGE).
  function logic [MAX_TILES-1:0] bad_tiles();
    logic [MAX_TILES-1:0] b = '0;
    for (int t = 0; t < TILES; t++)
      for (int a = 0; a < (1 << LAW) && pmem[t].exists(a); a++) begin
        if (instr_t'(pmem[t][a]).op == OP_EDGE) break;
        if (breaks_rule(pmem[t][a])) begin
          b[t] = 1'b1;
          break;
        end
      end
    return b;
  endfunction

  // Tell the scoreboard which tiles must have raised error since the last reset.
  function void send_tiles();
    system_link_item l = system_link_item::type_id::create("tiles");
    l.kind = LINK_TILES;
    l.what = "tiles that raised error";
    l.want = 64'(terr);
    link_ap.write(l);
  endfunction

  // What a command does to the model, and what its result must be (null: it has no result).
  function system_expect predict(cmd_t c);
    system_expect e = null;
    int unsigned  t = c.tile;
    case (c.op)
      CMD_WRITE: begin
        if (t >= TILES) err = 1'b1;
        else if (int'(c.addr[ROW_AW-1:0]) >= SCRATCH_LO) scratch[phys(t, c.addr[ROWF_W-1:0])] = c.data[63:0];
      end
      CMD_READ: begin
        e = new();
        if (t >= TILES) begin
          e.check = 1'b1;
          e.want  = '0;
          err     = 1'b1;
        end else if (int'(c.addr[ROW_AW-1:0]) >= SCRATCH_LO && scratch.exists(phys(t, c.addr[ROWF_W-1:0]))) begin
          e.check = 1'b1;
          e.want  = scratch[phys(t, c.addr[ROWF_W-1:0])];
        end
      end
      CMD_RUN: begin
        bit tile_err;
        if (pmem_new) bad = bad_tiles();
        pmem_new    = 1'b0;
        e           = new();
        e.is_run    = 1'b1;
        e.n         = c.data[31:0];
        tile_err    = e.n != 0 && bad != '0;      // a bad tile raises error in this RUN's first cycle
        e.ran       = e.n == 0 ? 0 : (err || tile_err) ? 1 : e.n;
        runs       += e.ran;
        err        |= tile_err;
        if (tile_err) terr |= bad;
        e.from_tile = terr != '0;
        e.check     = 1'b1;
        e.want      = {31'b0, err, 32'(runs)};
      end
      default: begin                                        // LOAD
        case (load_sel_e'(c.addr[ADDR_W-1:LADDR_W]))
          LOAD_PROG:     if (t >= TILES) err = 1'b1;
                         else begin
                           pmem[t][int'(c.addr[LADDR_W-1:0])] = c.data[IW-1:0];
                           pmem_new = 1'b1;
                         end
          LOAD_FF_BASE:  if (t >= TILES) err = 1'b1; else ff_base[t] = c.data[AW-1:0];
          LOAD_XCHG_LEN: if (int'(c.data[XLW-1:0]) > XCHG_DEPTH) err = 1'b1;
          default: ;
        endcase
      end
    endcase
    if (e != null) e.what = cmd_str(c);
    return e;
  endfunction

  // ---- Sending -----------------------------------------------------------------------------
  function int unsigned gap();
    return ($urandom_range(99) < cfg.p_gap) ? $urandom_range(cfg.gap_max, 1) : 0;
  endfunction

  // Send one command. Its expectation joins the queue before the command can be taken, so the
  // result always finds it.
  task send(cmd_t c, system_expect e);
    hostlink_cmd_seq s = hostlink_cmd_seq::type_id::create("s");
    s.it     = hostlink_cmd_item::type_id::create("it");
    s.it.c   = c;
    s.it.gap = gap();
    if (e != null) exp_q.push_back(e);
    s.start(cmd_sqr);
    progress++;
  endtask

  // Send a command whose result, if it has one, is predicted by the model.
  task issue(cmd_t c);
    send(c, predict(c));
  endtask

  static function cmd_t make(cmd_op_e op, int unsigned tile, int unsigned addr, logic [DATA_W-1:0] data);
    cmd_t c;
    c.op   = op;
    c.tile = TILE_W'(tile);
    c.addr = ADDR_W'(addr);
    c.data = data;
    return c;
  endfunction

  static function cmd_t make_load(load_sel_e sel, int unsigned tile, int unsigned addr, logic [DATA_W-1:0] word);
    return make(CMD_LOAD, tile, {sel, LADDR_W'(addr)}, word);
  endfunction

  // ---- The work items ----------------------------------------------------------------------
  task do_load();
    for (int k = 0; k < TILES; k++) begin
      foreach (prog[k][i]) issue(make_load(LOAD_PROG, k, i, DATA_W'(prog[k][i])));
      issue(make_load(LOAD_FF_BASE, k, 0, DATA_W'(FF_BASE[k])));
    end
    foreach (xchg[i]) issue(make_load(LOAD_XCHG, 0, i, DATA_W'(design_xchg_word(xchg[i]))));
    issue(make_load(LOAD_XCHG_LEN, 0, 0, DATA_W'(N_XCHG)));
    for (int i = 0; i < N_INIT; i++)
      issue(make(CMD_WRITE, INIT_TILE[i], INIT_FIELD[i], INIT_VALUE[i] ? '1 : '0));
  endtask

  task do_cycle(system_cycle_item it);
    int unsigned   n   = it.n_run != 0 ? it.n_run : $urandom_range(cfg.run_n_max, cfg.run_n_min);
    bit            rb  = $urandom_range(99) < cfg.p_reads_before_run;
    bit            fb  = $urandom_range(99) < cfg.p_ff_base_before_run;
    int unsigned   st  = $urandom_range(TILES - 1);
    logic [ROWF_W-1:0] sf = {1'($urandom), ROW_AW'($urandom_range((1 << ROW_AW) - 1, SCRATCH_LO))};
    cycle_result   res = cycle_result::type_id::create("system_result");
    system_ref_job job = new();
    if (n == 0) `uvm_fatal("CYCLE", "a simulated cycle needs a RUN of 1 or more")
    if (rb) issue(make(CMD_WRITE, st, sf, {(DATA_W - 64)'(0), $urandom, $urandom}));
    for (int w = 0; w < N_IN_WR; w++) begin
      logic [63:0] row;
      for (int i = 0; i < LANES; i++) row[i] = it.in_vec[i][IN_WR_BIT[w]];
      issue(make(CMD_WRITE, IN_WR_TILE[w], IN_WR_FIELD[w], DATA_W'(row)));
    end
    if (fb) for (int k = 0; k < TILES; k++) issue(make_load(LOAD_FF_BASE, k, 0, DATA_W'(FF_BASE[k])));
    if (rb) repeat (3) issue(make(CMD_READ, st, sf, '0));
    issue(make(CMD_RUN, 0, 0, DATA_W'(n)));
    job.in_vec = it.in_vec;
    job.n      = n;
    job.sample = it.compare;
    ref_left++;
    ref_mb.put(job);
    res.cycle = n_compared;
    if (it.compare) n_compared++;
    for (int k = 0; k < N_OUT; k++) begin
      cmd_t         c = make(CMD_READ, OUT_TILE[k], OUT_FIELD[k], '0);
      system_expect e = predict(c);
      e.res     = res;
      e.out_k   = k;
      e.last    = k == N_OUT - 1;
      e.compare = it.compare;
      send(c, e);
    end
    cycles_sent++;
  endtask

  task do_cmds(system_cycle_item it);
    foreach (it.cmds[i]) issue(it.cmds[i]);
  endtask

  task wait_idle();
    while (exp_q.size() > 0 || ref_left > 0) @(posedge v.host_clk);
  endtask

  // Pulse rst_n. Every result still expected is lost by the specification, so the queue is
  // emptied as rst_n falls; a result that arrives after that is an extra one.
  task do_reset(system_cycle_item it);
    real slow = hcfg.vif.host_ns > hcfg.vif.cluster_ns ? hcfg.vif.host_ns : hcfg.vif.cluster_ns;
    real len  = it.reset_ns > 0.0 ? it.reset_ns : 3.0 * slow;
    wait_idle();
    case (it.reset_mode)
      RST_IN_RUN: begin
        issue(make(CMD_RUN, 0, 0, DATA_W'(20)));       // about 20 x 53 clocks of busy on acc2
        do @(posedge v.cluster_clk); while (v.start !== 1'b1);
        repeat ($urandom_range(200, 1)) @(posedge v.cluster_clk);
      end
      RST_IN_READS: begin
        int unsigned seen = 0, waited = 0;
        for (int k = 0; k < 12; k++) issue(make(CMD_READ, OUT_TILE[k % N_OUT], OUT_FIELD[k % N_OUT], '0));
        // the last READs are still to go out, or in flight: catch one of them in flight
        do begin
          @(posedge v.cluster_clk);
          waited++;
        end while (v.row_re !== 1'b1 && waited < 100);
        repeat ($urandom_range(HOST_RD_LAT - 2, 0)) @(posedge v.cluster_clk);
      end
      default: @(posedge v.cluster_clk);
    endcase
    #0.3;                                         // off every clock edge of this time step
    send_tiles();
    v.rst_n = 1'b0;
    exp_q.delete();
    model_reset();
    #(len);
    v.rst_n = 1'b1;
    repeat (2) @(posedge v.host_clk);
  endtask

  // ---- Threads -----------------------------------------------------------------------------
  task run_phase(uvm_phase phase);
    r.ref_clk <= 1'b0;
    r.sample  <= 1'b0;
    model_reset();
    wait (v.rst_n === 1'b1);
    fork
      take_results();
      run_reference();
    join_none
    do_load();
    `uvm_info("LOAD", $sformatf("%s: %0d tiles, longest program %0d instructions, %0d exchange entries, from %s",
                                DESIGN_TOP, TILES, LONGEST, N_XCHG, lcfg.prog_file), UVM_LOW)
    forever begin
      cycle_item        base;
      system_cycle_item it;
      seq_item_port.get_next_item(base);
      if (!$cast(it, base)) `uvm_fatal("ITEM", "the controller takes system_cycle_item only")
      case (it.kind)
        SYS_CYCLE: do_cycle(it);
        SYS_LOAD:  do_load();
        SYS_CMDS:  do_cmds(it);
        SYS_RESET: do_reset(it);
        default:   wait_idle();
      endcase
      seq_item_port.item_done();
    end
  endtask

  // Results, in command order, against the queue of expectations.
  task take_results();
    forever begin
      hostlink_obs  o;
      system_expect e;
      rsp_fifo.get(o);
      if (o.kind != OBS_RSP) continue;
      progress++;
      if (exp_q.size() == 0) begin
        system_link_item l = system_link_item::type_id::create("extra");
        l.kind = LINK_EXTRA;
        l.got  = o.value;
        l.what = "nothing";
        link_ap.write(l);
        continue;
      end
      e = exp_q.pop_front();
      if (e.res != null) begin
        for (int i = 0; i < LANES; i++) begin
          e.res.out_vec[i][e.out_k] = o.value[i];
          e.res.known[i][e.out_k]   = 1'b1;
        end
        if (e.last && e.compare) ap.write(e.res);
      end
      if (e.check) link_ap.write(link_of(e, LINK_CHECK, o.value));
    end
  endtask

  function system_link_item link_of(system_expect e, link_kind_e kind, logic [63:0] got);
    system_link_item l = system_link_item::type_id::create("link");
    l.kind   = kind;
    l.what   = e.what;
    l.got    = got;
    l.want   = e.want;
    l.is_run = e.is_run;
    l.n      = e.n;
    l.ran    = e.ran;
    l.from_tile = e.from_tile;
    return l;
  endfunction

  // The 64 reference copies: the inputs of each simulated cycle, N clocks, sampled before the N-th.
  task run_reference();
    forever begin
      system_ref_job job;
      ref_mb.get(job);
      @(negedge v.host_clk);
      for (int i = 0; i < LANES; i++) r.in_vec[i] <= job.in_vec[i];
      repeat (job.n - 1) begin
        @(negedge v.host_clk) r.ref_clk <= 1'b1;
        @(negedge v.host_clk) r.ref_clk <= 1'b0;
      end
      if (job.sample) begin
        @(negedge v.host_clk) r.sample <= 1'b1;   // outputs have settled; ref_monitor samples
        @(negedge v.host_clk) r.sample <= 1'b0;
      end
      @(negedge v.host_clk) r.ref_clk <= 1'b1;
      @(negedge v.host_clk) r.ref_clk <= 1'b0;
      ref_left--;
    end
  endtask

  // Results still expected at the end were lost.
  function void check_phase(uvm_phase phase);
    foreach (exp_q[i]) link_ap.write(link_of(exp_q[i], LINK_LOST, 'x));
    send_tiles();
  endfunction
endclass
