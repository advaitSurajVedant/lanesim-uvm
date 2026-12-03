// isa_uvm_pkg: a UVM environment that checks a pipelined tile instruction by instruction.
//
// The tile under test is v2, or v3 in a build with +define+ISA_V3 (`make isa-regress-v3`); the
// diagram says v2 for either. g_dut and g_banks (isa_gen_pkg) say which.
//
// Two tiles sit side by side, each behind its own agent: v0 (the single-cycle reference, wrapped to
// the same host port) and v2 (the pipeline under test). A virtual sequence sends every host
// operation to both: load a program, write rows, run, read rows back. Each agent's monitor watches
// its tile's host port and reports what happened; the scoreboard replays those observations on an
// instruction-set model (isa_model) and checks every row read, every error flag and every cycle
// count, separately for each tile.
//
//                         +----------------------------------------------------------+
//                         | isa_env                                                  |
//   test                  |   +-------------+   host_item   +-----------+            |
//    |                    |   | agent v0    |--sequencer--->| driver    |--> v0 tile |
//    v                    |   |             |               | monitor   |<--         |
//  isa_vseq ---> isa_vsqr-|-->+-------------+               +-----------+            |
//  (same items            |   | agent v2    |--sequencer--->| driver    |--> v2 tile |
//   to both)              |   |             |               | monitor   |<--         |
//                         |   +-------------+               +-----+-----+            |
//                         |                       host_obs        |                  |
//                         |              +------------------------+--------+         |
//                         |              v                                 v         |
//                         |   isa_scoreboard (a model per tile)    isa_coverage (v2) |
//                         +----------------------------------------------------------+
//
// Why a model and not just v0 == v2: if the model, v0 and v2 all agree, the instruction set, the
// reference and the pipeline are right; if only v2 disagrees, the pipeline is wrong; if v0 and v2
// agree but not with the model, the reading of the spec is wrong, and the log says which.
package isa_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import lanesim_pkg::*;
  import isa_gen_pkg::*;

  localparam int LANES      = DEFAULT_LANES;
  localparam int PROG_DEPTH = 1024;

  // ==========================================================================================
  // Transactions
  // ==========================================================================================
  typedef enum {H_PROG, H_WRITE, H_RUN, H_READ} host_kind_e;

  // One host operation, sent by a sequence to a driver.
  class host_item extends uvm_sequence_item;
    `uvm_object_utils(host_item)
    host_kind_e    kind;
    string         prog_name = "";
    logic [AW-1:0] ff_base;            // H_PROG: the program's flip-flop base
    instr_t        words[$];           // H_PROG: written from address 0
    row_t          fields[$];          // H_WRITE, H_READ
    row_val_t      values[$];          // H_WRITE

    function new(string name = "host_item");
      super.new(name);
    endfunction

    function void do_copy(uvm_object rhs);
      host_item r;
      super.do_copy(rhs);
      $cast(r, rhs);
      kind = r.kind; prog_name = r.prog_name; ff_base = r.ff_base;
      words = r.words; fields = r.fields; values = r.values;
    endfunction

    function string convert2string();
      case (kind)
        H_PROG:  return $sformatf("PROG %s: %0d words, ff_base %0d", prog_name, words.size(), ff_base);
        H_WRITE: return $sformatf("WRITE %0d rows", fields.size());
        H_RUN:   return "RUN";
        H_READ:  return $sformatf("READ %0d rows", fields.size());
      endcase
      return "?";
    endfunction
  endclass

  // One thing a monitor saw on a tile's host port.
  typedef enum {O_PROG_WRITE, O_ROW_WRITE, O_RUN, O_ROW_READ} obs_kind_e;

  class host_obs extends uvm_object;
    `uvm_object_utils(host_obs)
    obs_kind_e     kind;
    string         tile;               // "v0" or "v2"
    logic [AW-1:0] ff_base;
    int unsigned   addr;               // O_PROG_WRITE
    instr_t        word;               // O_PROG_WRITE
    row_t          field;              // O_ROW_WRITE, O_ROW_READ
    row_val_t      value;              // O_ROW_WRITE, O_ROW_READ
    int unsigned   clocks;             // O_RUN: start to done
    logic          error;              // O_RUN: error flag after the run
    int unsigned   cycles;             // O_RUN: cycle counter after the run

    function new(string name = "host_obs");
      super.new(name);
    endfunction
  endclass

  // ==========================================================================================
  // The instruction-set model: what any LaneSim tile must do, written as plainly as possible
  // ==========================================================================================
  class isa_model;
    instr_t      prog [PROG_DEPTH];
    row_val_t    rows [ROWS];
    bit          bank   = 1'b0;
    bit          error  = 1'b0;
    int unsigned cycles = 0;
    int unsigned banks  = 1;           // 4: v3's bank rule (source k in bank k), else error

    function new();
      foreach (prog[i]) prog[i] = mk_op(OP_NOP);
      foreach (rows[i]) rows[i] = 'x;
    endfunction

    function int unsigned phys(row_t r, logic [AW-1:0] ff_base);
      return phys_row(r, ff_base, bank);
    endfunction

    // Run from address 0 until EDGE. Returns the instructions executed, EDGE included.
    function int unsigned run(logic [AW-1:0] ff_base);
      for (int unsigned pc = 0; pc < PROG_DEPTH; pc++) begin
        instr_t w = prog[pc];
        case (w.op)
          OP_LUT: begin
            row_val_t a0, a1, a2, a3, y;
            if (banks == 4 && (w.src0.addr[2:1] != 2'd0 || w.src1.addr[2:1] != 2'd1 ||
                               w.src2.addr[2:1] != 2'd2 || w.src3.addr[2:1] != 2'd3)) begin
              error = 1'b1;                    // the result is undefined: the row becomes x
              rows[phys(w.dst, ff_base)] = 'x;
              continue;
            end
            a0 = rows[phys(w.src0, ff_base)];
            a1 = rows[phys(w.src1, ff_base)];
            a2 = rows[phys(w.src2, ff_base)];
            a3 = rows[phys(w.src3, ff_base)];
            for (int i = 0; i < LANES; i++) y[i] = w.tt[{a3[i], a2[i], a1[i], a0[i]}];
            rows[phys(w.dst, ff_base)] = y;
          end
          OP_EDGE: begin
            bank = ~bank;
            cycles++;
            return pc + 1;
          end
          OP_NOP: ;
          default: error = 1'b1;               // unknown opcode: flagged, runs as a NOP
        endcase
      end
      error = 1'b1;                            // no EDGE before the end of program memory
      return PROG_DEPTH;
    endfunction
  endclass

  // ==========================================================================================
  // Agent: driver, monitor, sequencer for one tile
  // ==========================================================================================
  class tile_agent_cfg extends uvm_object;
    `uvm_object_utils(tile_agent_cfg)
    virtual lanesim_if vif;
    string             tile = "dut";
    function new(string name = "tile_agent_cfg");
      super.new(name);
    endfunction
  endclass

  typedef uvm_sequencer #(host_item) tile_sequencer;

  class tile_driver extends uvm_driver #(host_item);
    `uvm_component_utils(tile_driver)
    tile_agent_cfg     cfg;
    virtual lanesim_if t;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      if (!uvm_config_db #(tile_agent_cfg)::get(this, "", "cfg", cfg))
        `uvm_fatal("NOCFG", "tile_agent_cfg not set")
      t = cfg.vif;
    endfunction

    task run_phase(uvm_phase phase);
      t.prog_we <= 1'b0;
      t.row_we  <= 1'b0;
      t.row_re  <= 1'b0;
      t.start   <= 1'b0;
      t.ff_base <= '0;
      wait (t.rst_n === 1'b1);
      forever begin
        host_item it;
        seq_item_port.get_next_item(it);
        case (it.kind)
          H_PROG:  load(it);
          H_WRITE: write_rows(it);
          H_RUN:   run();
          H_READ:  read_rows(it);
        endcase
        seq_item_port.item_done();
      end
    endtask

    task load(host_item it);
      @(negedge t.clk);
      t.ff_base <= it.ff_base;
      foreach (it.words[i]) begin
        t.prog_we    <= 1'b1;
        t.prog_addr  <= 10'(i);
        t.prog_wdata <= it.words[i];
        @(negedge t.clk);
      end
      t.prog_we <= 1'b0;
    endtask

    task write_rows(host_item it);
      @(negedge t.clk);
      foreach (it.fields[i]) begin
        t.row_we    <= 1'b1;
        t.row_addr  <= it.fields[i];
        t.row_wdata <= it.values[i];
        @(negedge t.clk);
      end
      t.row_we <= 1'b0;
    endtask

    task run();
      @(negedge t.clk) t.start <= 1'b1;
      @(negedge t.clk) t.start <= 1'b0;
      while (t.done !== 1'b1) @(negedge t.clk);
    endtask

    // Reads are pipelined: one row_re per clock; the monitor pairs each with its row_rvalid.
    task read_rows(host_item it);
      @(negedge t.clk);
      foreach (it.fields[i]) begin
        t.row_re   <= 1'b1;
        t.row_addr <= it.fields[i];
        @(negedge t.clk);
      end
      t.row_re <= 1'b0;
      repeat (3) @(negedge t.clk);           // let the last answers come back
    endtask
  endclass

  class tile_monitor extends uvm_monitor;
    `uvm_component_utils(tile_monitor)
    uvm_analysis_port #(host_obs) ap;
    tile_agent_cfg     cfg;
    virtual lanesim_if t;

    function new(string name, uvm_component parent);
      super.new(name, parent);
      ap = new("ap", this);
    endfunction

    function void build_phase(uvm_phase phase);
      if (!uvm_config_db #(tile_agent_cfg)::get(this, "", "cfg", cfg))
        `uvm_fatal("NOCFG", "tile_agent_cfg not set")
      t = cfg.vif;
    endfunction

    function host_obs make(obs_kind_e kind);
      host_obs o = host_obs::type_id::create("obs");
      o.kind    = kind;
      o.tile    = cfg.tile;
      o.ff_base = t.ff_base;
      return o;
    endfunction

    task run_phase(uvm_phase phase);
      row_t        pending[$];               // rows asked for, waiting for row_rvalid
      bit          running = 1'b0;
      int unsigned clocks  = 0;
      forever begin
        @(posedge t.clk);
        if (t.rst_n !== 1'b1) continue;
        if (t.prog_we === 1'b1 && t.busy !== 1'b1) begin
          host_obs o = make(O_PROG_WRITE);
          o.addr = t.prog_addr;
          o.word = t.prog_wdata;
          ap.write(o);
        end
        if (t.row_we === 1'b1 && t.busy !== 1'b1) begin
          host_obs o = make(O_ROW_WRITE);
          o.field = t.row_addr;
          o.value = t.row_wdata;
          ap.write(o);
        end
        if (t.row_rvalid === 1'b1) begin
          host_obs o = make(O_ROW_READ);
          if (pending.size() == 0) `uvm_error("MON", {cfg.tile, ": row_rvalid with no read outstanding"})
          else begin
            o.field = pending.pop_front();
            o.value = t.row_rdata;
            ap.write(o);
          end
        end
        if (t.row_re === 1'b1 && t.busy !== 1'b1) pending.push_back(t.row_addr);
        if (running) clocks++;
        if (t.start === 1'b1 && t.busy !== 1'b1) begin
          running = 1'b1;
          clocks  = 0;
        end else if (running && t.done === 1'b1) begin
          host_obs o = make(O_RUN);
          o.clocks = clocks;
          o.error  = t.error;
          o.cycles = t.cycles;
          ap.write(o);
          running = 1'b0;
        end
      end
    endtask
  endclass

  class tile_agent extends uvm_agent;
    `uvm_component_utils(tile_agent)
    tile_sequencer sqr;
    tile_driver    drv;
    tile_monitor   mon;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      sqr = tile_sequencer::type_id::create("sqr", this);
      drv = tile_driver::type_id::create("drv", this);
      mon = tile_monitor::type_id::create("mon", this);
    endfunction

    function void connect_phase(uvm_phase phase);
      drv.seq_item_port.connect(sqr.seq_item_export);
    endfunction
  endclass

  // ==========================================================================================
  // Scoreboard: each tile against its own copy of the model
  // ==========================================================================================
  class isa_scoreboard extends uvm_component;
    `uvm_component_utils(isa_scoreboard)
    uvm_tlm_analysis_fifo #(host_obs) fifo_v0;
    uvm_tlm_analysis_fifo #(host_obs) fifo_v2;

    isa_model    model [string];
    int unsigned runs [string], reads [string], mismatches [string], status_bad [string];
    longint unsigned clocks [string], executed [string];
    bit          bad_lane [LANES];
    int unsigned messages = 0, max_messages = 20;
    string       prog_name = "";            // set by the sequence, for messages

    function new(string name, uvm_component parent);
      super.new(name, parent);
      fifo_v0 = new("fifo_v0", this);
      fifo_v2 = new("fifo_v2", this);
      foreach (bad_lane[i]) bad_lane[i] = 1'b0;
    endfunction

    function void start_of_simulation_phase(uvm_phase phase);
      string tiles [2] = '{"v0", g_dut};
      foreach (tiles[k]) begin
        model[tiles[k]]      = new();
        if (tiles[k] != "v0") model[tiles[k]].banks = g_banks;
        runs[tiles[k]]       = 0;
        reads[tiles[k]]      = 0;
        mismatches[tiles[k]] = 0;
        status_bad[tiles[k]] = 0;
        clocks[tiles[k]]     = 0;
        executed[tiles[k]]   = 0;
      end
    endfunction

    task run_phase(uvm_phase phase);
      fork
        forever begin host_obs o; fifo_v0.get(o); check(o); end
        forever begin host_obs o; fifo_v2.get(o); check(o); end
      join
    endtask

    function void err(string id, string msg);
      if (messages++ < max_messages) `uvm_error(id, msg)
    endfunction

    function void check(host_obs o);
      isa_model m = model[o.tile];
      case (o.kind)
        O_PROG_WRITE: m.prog[o.addr] = o.word;
        O_ROW_WRITE:  m.rows[m.phys(o.field, o.ff_base)] = o.value;
        O_RUN: begin
          int unsigned n = m.run(o.ff_base);
          runs[o.tile]++;
          clocks[o.tile]   += o.clocks;
          executed[o.tile] += n;
          if (o.error !== m.error || o.cycles != m.cycles) begin
            status_bad[o.tile]++;
            err("STATUS", $sformatf("%s, %s: after the run error = %0b, cycles = %0d; the model says %0b, %0d",
                                    o.tile, prog_name, o.error, o.cycles, m.error, m.cycles));
          end
        end
        O_ROW_READ: begin
          row_val_t want = m.rows[m.phys(o.field, o.ff_base)];
          reads[o.tile]++;
          if (o.value !== want && !$isunknown(want)) begin
            row_val_t diff = o.value ^ want;
            mismatches[o.tile]++;
            for (int i = 0; i < LANES; i++) if (diff[i] !== 1'b0) bad_lane[i] = 1'b1;
            err("MISMATCH", $sformatf("%s, %s, run %0d: row %0d%s (physical %0d, bank %0b) is %h, the model says %h",
                                      o.tile, prog_name, runs[o.tile], o.field.addr, o.field.nb ? "n" : "",
                                      m.phys(o.field, o.ff_base), m.bank, o.value, want));
          end
        end
      endcase
    endfunction

    function void report_phase(uvm_phase phase);
      int unsigned lanes_ok = 0;
      foreach (bad_lane[i]) if (!bad_lane[i]) lanes_ok++;
      `uvm_info("SCOREBOARD", $sformatf({"\n",
        "  tile  runs   rows read   mismatches  status   clocks/instruction\n",
        "  v0  %6d  %10d  %11d  %6d   %0.3f\n",
        "  %s  %6d  %10d  %11d  %6d   %0.3f\n",
        "  simulated cycles  %0d\n",
        "  mismatches        %0d   <- rows that differ from the model, both tiles\n",
        "  lanes passed      %0d / %0d"},
        runs["v0"], reads["v0"], mismatches["v0"], status_bad["v0"], ratio(clocks["v0"], executed["v0"]),
        g_dut, runs[g_dut], reads[g_dut], mismatches[g_dut], status_bad[g_dut], ratio(clocks[g_dut], executed[g_dut]),
        runs[g_dut], mismatches["v0"] + mismatches[g_dut] + status_bad["v0"] + status_bad[g_dut],
        lanes_ok, LANES), UVM_NONE)
      if (runs[g_dut] == 0) `uvm_error("SCOREBOARD", "no runs were checked")
      if (runs["v0"] != runs[g_dut] || reads["v0"] != reads[g_dut])
        `uvm_error("SCOREBOARD", "the two tiles did not see the same number of runs and reads")
    endfunction

    function real ratio(longint unsigned a, longint unsigned b);
      return b == 0 ? 0.0 : real'(a) / real'(b);
    endfunction
  endclass

  // ==========================================================================================
  // Coverage: what the programs on v2 exercised
  // ==========================================================================================
  typedef enum {SK_CONST, SK_ROW, SK_FF_CUR, SK_FF_NEXT} src_kind_e;
  typedef enum {TT_ZERO, TT_ONE, TT_COPY, TT_OTHER} tt_kind_e;

  class isa_coverage extends uvm_subscriber #(host_obs);
    `uvm_component_utils(isa_coverage)
    instr_t      prog [PROG_DEPTH];
    int unsigned runs = 0;

    // Read-after-write distance, per source slot. 0 = no write earlier in this run.
    // Priority: the source matches two in-flight writes and must take the younger one.
    covergroup cg_raw with function sample(int unsigned d, int unsigned slot, bit prio);
      option.per_instance = 1;
      cp_dist: coverpoint d {
        bins none    = {0};
        bins d1      = {1};       // v2: bypass from WB              v3: forwarded in EX
        bins d2      = {2};       // v2: from the write before       v3: in OP
        bins d3      = {3};       // v2: from the one before that    v3: in RD2, from WB
        bins d4      = {4};       // v2: the first from the RAM      v3: in RD2, from WB+1
        bins d5      = {5};       //                                 v3: in RD2, from WB+2
        bins far     = {[6:$]};   // v3: the first from the RAM
      }
      cp_slot: coverpoint slot { bins s[] = {[0:3]}; }
      cp_prio: coverpoint prio { bins single = {0}; bins youngest_wins = {1}; }
      x_dist_slot: cross cp_dist, cp_slot;
      x_prio_slot: cross cp_prio, cp_slot { ignore_bins single = binsof(cp_prio.single); }
    endgroup

    covergroup cg_instr with function sample(op_e op, src_kind_e sk, bit dst_ff, tt_kind_e tk);
      option.per_instance = 1;
      cp_op:    coverpoint op { bins nop = {OP_NOP}; bins lut = {OP_LUT}; bins edge_ = {OP_EDGE};
                                bins unknown = default; }
      cp_src:   coverpoint sk;
      cp_dst:   coverpoint dst_ff { bins comb_row = {0}; bins ff_next = {1}; }
      cp_tt:    coverpoint tk;
    endgroup

    covergroup cg_run with function sample(bit bank, int unsigned len, bit ran_off, bit error);
      option.per_instance = 1;
      cp_bank:  coverpoint bank;
      cp_len:   coverpoint len {
        bins len_1     = {1};
        bins len_2_5   = {[2:5]};       // shorter than the pipeline
        bins len_6_40  = {[6:40]};
        bins len_41_up = {[41:PROG_DEPTH-1]};
        bins full      = {PROG_DEPTH};
      }
      cp_end:   coverpoint ran_off { bins edge_ = {0}; bins ran_off_end = {1}; }
      cp_error: coverpoint error;
      x_bank_len: cross cp_bank, cp_len { ignore_bins full = binsof(cp_len.full); }
    endgroup

    logic [AW-1:0] ff_base;
    bit            bank = 1'b0;

    function new(string name, uvm_component parent);
      super.new(name, parent);
      cg_raw   = new();
      cg_instr = new();
      cg_run   = new();
      foreach (prog[i]) prog[i] = mk_op(OP_NOP);
    endfunction

    function src_kind_e src_kind(row_t r);
      if (r.addr < 2)        return SK_CONST;
      if (r.addr < ff_base)  return SK_ROW;
      return r.nb ? SK_FF_NEXT : SK_FF_CUR;
    endfunction

    function tt_kind_e tt_kind(logic [15:0] tt);
      if (tt == 16'h0000) return TT_ZERO;
      if (tt == 16'hffff) return TT_ONE;
      if (tt == 16'haaaa) return TT_COPY;
      return TT_OTHER;
    endfunction

    function void write(host_obs t);
      case (t.kind)
        O_PROG_WRITE: prog[t.addr] = t.word;
        O_RUN:        sample_run(t);
        default: ;
      endcase
    endfunction

    function void sample_run(host_obs t);
      instr_t words[$];
      raw4_t  raw[$];
      ff_base = t.ff_base;
      for (int unsigned pc = 0; pc < PROG_DEPTH; pc++) begin
        words.push_back(prog[pc]);
        if (prog[pc].op == OP_EDGE) break;
      end
      raw_distances(words, raw);
      foreach (words[j]) begin
        instr_t w = words[j];
        if (w.op != OP_LUT) cg_instr.sample(w.op, src_kind(w.src0), 1'b0, tt_kind(w.tt));
        else begin
          row_t s [4] = '{w.src0, w.src1, w.src2, w.src3};
          for (int k = 0; k < 4; k++) begin
            cg_instr.sample(w.op, src_kind(s[k]), w.dst.addr >= ff_base, tt_kind(w.tt));
            cg_raw.sample(raw[j][k], k, older_writer_in_flight(words, j, raw[j][k], s[k]));
          end
        end
      end
      cg_run.sample(bank, words.size(), words[words.size() - 1].op != OP_EDGE, t.error);
      if (words[words.size() - 1].op == OP_EDGE) bank = ~bank;
      runs++;
    endfunction

    // The source's latest writer is d slots back and another write to the same row is also
    // within forwarding reach (3 slots on v2, 5 on v3): the tile must pick the younger one.
    function bit older_writer_in_flight(const ref instr_t words[$], int j, int d, row_t s);
      int window = (g_banks == 4) ? 5 : 3;     // how far back forwarding reaches
      if (d == 0 || d >= window) return 1'b0;
      for (int i = j - d - 1; i >= 0 && i >= j - window; i--)
        if (words[i].op == OP_LUT && words[i].dst == s) return 1'b1;
      return 1'b0;
    endfunction

    function void report_phase(uvm_phase phase);
      `uvm_info("COVERAGE", $sformatf({"\n",
        "  read-after-write (distance x source slot, bypass priority)  %5.1f%%\n",
        "  instructions (opcode, source kind, destination, table)      %5.1f%%\n",
        "  runs (bank x length, how the run ended, error)              %5.1f%%\n",
        "  coverage          %0.1f%%   over %0d runs"},
        cg_raw.get_coverage(), cg_instr.get_coverage(), cg_run.get_coverage(),
        (cg_raw.get_coverage() + cg_instr.get_coverage() + cg_run.get_coverage()) / 3.0, runs), UVM_NONE)
    endfunction
  endclass

  // ==========================================================================================
  // Environment and virtual sequencer
  // ==========================================================================================
  class isa_vsqr extends uvm_sequencer;
    `uvm_component_utils(isa_vsqr)
    tile_sequencer sqr_v0, sqr_v2;
    isa_scoreboard sb;
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
  endclass

  class isa_env extends uvm_env;
    `uvm_component_utils(isa_env)
    tile_agent     ag_v0, ag_v2;
    isa_scoreboard sb;
    isa_coverage   cov;
    isa_vsqr       vsqr;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      ag_v0 = tile_agent::type_id::create("ag_v0", this);
      ag_v2 = tile_agent::type_id::create("ag_v2", this);
      sb    = isa_scoreboard::type_id::create("sb", this);
      cov   = isa_coverage::type_id::create("cov", this);
      vsqr  = isa_vsqr::type_id::create("vsqr", this);
    endfunction

    function void connect_phase(uvm_phase phase);
      ag_v0.mon.ap.connect(sb.fifo_v0.analysis_export);
      ag_v2.mon.ap.connect(sb.fifo_v2.analysis_export);
      ag_v2.mon.ap.connect(cov.analysis_export);
      vsqr.sqr_v0 = ag_v0.sqr;
      vsqr.sqr_v2 = ag_v2.sqr;
      vsqr.sb     = sb;
    endfunction
  endclass

  // ==========================================================================================
  // Sequences
  // ==========================================================================================
  // Sends one host_item to a tile's sequencer.
  class host_seq extends uvm_sequence #(host_item);
    `uvm_object_utils(host_seq)
    host_item it;
    function new(string name = "host_seq");
      super.new(name);
    endfunction
    task body();
      host_item req = host_item::type_id::create("req");
      req.copy(it);
      start_item(req);
      finish_item(req);
    endtask
  endclass

  // Base virtual sequence: every operation goes to both tiles at the same time.
  class isa_vseq_base extends uvm_sequence;
    `uvm_object_utils(isa_vseq_base)
    `uvm_declare_p_sequencer(isa_vsqr)

    function new(string name = "isa_vseq_base");
      super.new(name);
    endfunction

    task both(host_item it);
      host_seq s0 = host_seq::type_id::create("s0");
      host_seq s2 = host_seq::type_id::create("s2");
      s0.it = it;
      s2.it = it;
      fork
        s0.start(p_sequencer.sqr_v0);
        s2.start(p_sequencer.sqr_v2);
      join
    endtask

    task load(isa_prog p);
      host_item it = host_item::type_id::create("prog");
      it.kind = H_PROG; it.prog_name = p.name; it.ff_base = AW'(p.ff_base); it.words = p.words;
      p_sequencer.sb.prog_name = p.name;
      both(it);
      write(p.init_fields, p.init_values);
    endtask

    task write(row_t fields[$], row_val_t values[$]);
      host_item it = host_item::type_id::create("write");
      it.kind = H_WRITE; it.fields = fields; it.values = values;
      if (fields.size() > 0) both(it);
    endtask

    task run();
      host_item it = host_item::type_id::create("run");
      it.kind = H_RUN;
      both(it);
    endtask

    task read(row_t fields[$]);
      host_item it = host_item::type_id::create("read");
      it.kind = H_READ; it.fields = fields;
      if (fields.size() > 0) both(it);
    endtask

    // Load a program, then n_runs times: new random inputs, run, read back every row it uses.
    task run_prog(isa_prog p, int unsigned n_runs);
      `uvm_info("PROG", p.summary(), UVM_MEDIUM)
      load(p);
      repeat (n_runs) begin
        row_val_t vals[$];
        foreach (p.in_fields[i]) vals.push_back(isa_prog::rand_row());
        write(p.in_fields, vals);
        run();
        read(p.check_fields);
      end
    endtask
  endclass

  // Random programs, with the knobs constrained by the test.
  class isa_random_vseq extends isa_vseq_base;
    `uvm_object_utils(isa_random_vseq)
    int unsigned n_progs  = 50;
    int unsigned n_runs   = 4;
    int unsigned min_hazard = 0;            // raise to make reads of recent results more likely
    int unsigned max_nop    = 30;
    int unsigned min_ff_dst = 0;

    function new(string name = "isa_random_vseq");
      super.new(name);
    endfunction

    task body();
      for (int unsigned n = 0; n < n_progs; n++) begin
        isa_prog p = new();
        p.name = $sformatf("%s.prog%0d", get_name(), n);
        p.banks = g_banks;
        if (!p.randomize() with { p_hazard >= min_hazard; p_nop <= max_nop;
                                  p_ff_dst >= min_ff_dst; })
          `uvm_fatal("RAND", "could not randomize the program knobs")
        p.build();
        run_prog(p, n_runs);
      end
    endtask
  endclass

  // UVM checks component names with a regular expression, which needs DPI. Built with UVM_NO_DPI
  // (as Verilator needs), it warns about every name instead, so the top turns the check off.
  class isa_skip_name_check extends uvm_visitor #(uvm_component);
    function new(string name = "isa_skip_name_check");
      super.new(name);
    endfunction
    virtual function void visit(uvm_component node);
    endfunction
  endclass

endpackage
