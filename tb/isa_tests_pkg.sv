// isa_tests_pkg: the instruction-level UVM tests for the v2 and v3 tiles.
//
// Every hand-written program keeps v3's bank rule (source k of a LUT reads a row in bank k,
// addr[2:1] == k), so the same tests run on both; v2 simply has no such rule. The random tests
// keep it when g_banks = 4.
//
//   test               what it runs                                        what it is for
//   -----------------  --------------------------------------------------  ------------------------------
//   isa_smoke_test     one short hand-written program, 3 runs              the environment works
//   isa_bypass_test    every read-after-write distance 1..7 on every        each bypass path, by itself,
//                      source slot, NOP and LUT gaps, priority, chains,     and the corner cases around it
//                      flip-flop banks, EDGE right behind a write
//   isa_short_test     programs shorter than the pipeline: EDGE only,       fetch stop, squash, drain
//                      NOP + EDGE, 2..6 instructions
//   isa_random_test    random programs, mixed knobs                        everything, a little
//   isa_hazard_test    random, most sources read a result 1..5 slots old   the bypass under load
//   isa_ff_test        random, many flip-flop writes, 12 runs each         bank flips across runs
//   isa_host_test      every row written and read back, both banks          the host port and bank rule
//   isa_error_test     a LUT that breaks the bank rule (v3); unknown        error flag, stopping at the end
//                      opcode; a program with no EDGE
//   isa_closure_test   all of the above in one simulation                  coverage in one place: must
//                                                                          reach 100% of every covergroup
//
//   +PROGS=n  programs for the random tests      +RUNS=n  runs per program
package isa_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import lanesim_pkg::*;
  import isa_gen_pkg::*;
  import isa_uvm_pkg::*;

  // ==========================================================================================
  // Base test
  // ==========================================================================================
  class isa_base_test extends uvm_test;
    `uvm_component_utils(isa_base_test)
    isa_env      env;
    int unsigned progs = 60;
    int unsigned runs  = 4;

    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction

    function void build_phase(uvm_phase phase);
      int unsigned v;
      env = isa_env::type_id::create("env", this);
      if ($value$plusargs("PROGS=%d", v)) progs = v;
      if ($value$plusargs("RUNS=%d", v))  runs  = v;
    endfunction

    // Override: the virtual sequence this test runs.
    virtual function isa_vseq_base make_vseq();
      `uvm_fatal("NOSEQ", "this test does not say what to run")
      return null;
    endfunction

    task run_phase(uvm_phase phase);
      isa_vseq_base vs = make_vseq();
      phase.raise_objection(this);
      `uvm_info("TEST", $sformatf("%s: starting %s", get_type_name(), vs.get_type_name()), UVM_LOW)
      vs.start(env.vsqr);
      #100;
      phase.drop_objection(this);
    endtask
  endclass

  // A program with a small fixed row map, the same on v2 and v3:
  //   rows 0-7     constants: row 2b is 0, row 2b+1 is 1, in bank b
  //   rows 8-15    8 inputs, 2 per bank: in_row(b, i) is input i of bank b
  //   rows 16-47   comb rows, 8 per bank: comb(b, i)
  //   48-55        4 flip-flop pairs, one per bank: ff48 in bank 0, ff50 in 1, ff52 in 2, ff54 in 3
  // A row's bank is addr[2:1]. Directed sequences write their own words, then call make_map().
  function automatic isa_prog small_prog(string name);
    isa_prog p = new();
    p.name    = name;
    p.banks   = 4;
    p.ff_base = 48;
    p.n_ff    = 4;
    p.n_in    = 8;
    p.words.delete();
    return p;
  endfunction

  function automatic row_t zero(int b);  return fld(2 * b);      endfunction
  function automatic row_t one(int b);   return fld(2 * b + 1);  endfunction
  function automatic row_t in_row(int b, int i = 0);  return fld(8 + 2 * b + i);  endfunction
  function automatic row_t comb(int b, int i);  return fld(16 + 8 * (i / 2) + 2 * b + i % 2);  endfunction
  function automatic row_t ff(int b, bit nb = 1'b0);  return fld(48 + 2 * b, nb);  endfunction
  // the inputs of every bank, one per source slot, with one slot replaced
  function automatic void ins(output row_t s [4], input int i = 0);
    for (int b = 0; b < 4; b++) s[b] = in_row(b, i);
  endfunction

  // Truth table: y = src[a] ^ src[b] (a copy of src[a] when a == b).
  function automatic logic [15:0] tt_xor(int a, int b);
    logic [15:0] tt;
    for (int idx = 0; idx < 16; idx++) tt[idx] = (a == b) ? idx[a] : (idx[a] ^ idx[b]);
    return tt;
  endfunction


  // ==========================================================================================
  // isa_smoke_test
  // ==========================================================================================
  class isa_smoke_vseq extends isa_vseq_base;
    `uvm_object_utils(isa_smoke_vseq)
    function new(string name = "isa_smoke_vseq");
      super.new(name);
    endfunction
    task body();
      isa_prog p = small_prog("smoke");
      // a = in0 ^ in1; b = a & in3; next ff50 = b | ff50; then EDGE
      p.lut(tt_xor(0, 1), in_row(0), in_row(1), zero(2), zero(3), comb(0, 0));
      p.lut(16'h8888,     comb(0, 0), in_row(1, 1), zero(2), zero(3), comb(0, 1));  // and of src0, src1
      p.lut(16'heeee,     comb(0, 1), ff(1), zero(2), zero(3), ff(1, 1));         // or of src0, src1
      p.edge_();
      p.make_map();
      run_prog(p, 3);
    endtask
  endclass

  class isa_smoke_test extends isa_base_test;
    `uvm_component_utils(isa_smoke_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function isa_vseq_base make_vseq();
      return isa_smoke_vseq::type_id::create("smoke");
    endfunction
  endclass

  // ==========================================================================================
  // isa_bypass_test: directed hazards
  // ==========================================================================================
  class isa_bypass_vseq extends isa_vseq_base;
    `uvm_object_utils(isa_bypass_vseq)
    function new(string name = "isa_bypass_vseq");
      super.new(name);
    endfunction

    // One writer, d - 1 slots of filler (NOPs or unrelated LUTs), one reader in source slot k.
    task distance(int d, int k, bit lut_filler);
      isa_prog p = small_prog($sformatf("raw_d%0d_slot%0d_%s", d, k, lut_filler ? "luts" : "nops"));
      row_t    s [4];
      ins(s);
      p.lut(16'h6996, s[0], s[1], s[2], s[3], comb(k, 0));                        // writer
      for (int f = 1; f < d; f++) begin
        if (lut_filler) p.lut(16'h1ee1, in_row(0, f % 2), one(1), in_row(2, (f + 1) % 2), zero(3),
                              comb(f % 4, 1 + f / 4));
        else            p.nop();
      end
      s[k] = comb(k, 0);                                                           // reader
      p.lut(tt_xor(k, (k + 1) % 4), s[0], s[1], s[2], s[3], comb((k + 2) % 4, 6));
      p.edge_();
      p.make_map();
      run_prog(p, 2);
    endtask

    // All four sources read results 1, 2, 3 and 4 slots old, in every rotation: source j reads
    // writer (j + rot) % 4, which writes a row in bank j.
    task all_four(int rot);
      isa_prog p = small_prog($sformatf("four_sources_rot%0d", rot));
      row_t    s [4];
      ins(s);
      for (int w = 0; w < 4; w++)
        p.lut(tt_xor(w, (w + 1) % 4), s[0], s[1], s[2], s[3], comb((w - rot + 4) % 4, 2));
      for (int j = 0; j < 4; j++) s[j] = comb(j, 2);
      p.lut(16'h6996, s[0], s[1], s[2], s[3], comb(0, 3));
      p.edge_();
      p.make_map();
      run_prog(p, 2);
    endtask

    // The same row written more than once in the 5 slots before a read: the youngest write must
    // win. mask bit 4 is 5 slots before the reader, bit 0 the slot just before it.
    task priority_(int mask);
      isa_prog p = small_prog($sformatf("youngest_wins_%05b", mask));
      for (int w = 0; w < 5; w++) begin
        if (mask[4 - w]) p.lut(tt_xor(w % 4, w % 4), in_row(0), in_row(1), in_row(2), in_row(3),
                              comb(0, 4));
        else             p.nop();
      end
      p.lut(16'haaaa, comb(0, 4), zero(1), zero(2), zero(3), comb(1, 4));
      p.edge_();
      p.make_map();
      run_prog(p, 2);
    endtask

    // A chain: LUT i reads LUT i-1 (distance 1) in source slot i % 4 and LUT i-2 (distance 2)
    // in slot (i + 3) % 4, so LUT i writes bank (i + 1) % 4 and the result goes round all four
    // sources.
    task chain(int len);
      isa_prog p = small_prog($sformatf("chain_%0d", len));
      row_t    s [4];
      row_t    prev, prev2;
      ins(s);
      prev  = comb(1, 5);
      prev2 = in_row(0);
      p.lut(16'h6996, s[0], s[1], s[2], s[3], prev);
      for (int i = 1; i < len; i++) begin
        row_t d;
        ins(s, i % 2);
        s[i % 4]       = prev;                                  // in bank i % 4
        s[(i + 3) % 4] = prev2;                                 // in bank (i - 1) % 4
        d              = comb((i + 1) % 4, 5 + (i / 4) % 3);
        p.lut(16'h9669 ^ 16'(i), s[0], s[1], s[2], s[3], d);
        prev2 = prev;
        prev  = d;
      end
      p.edge_();
      p.make_map();
      run_prog(p, 2);
    endtask

    // Flip-flops: the pair's next row is in flight; the current row of the same pair is not.
    // Forwarding compares physical rows, so (48, nb=0) must NOT pick up the write to (48, nb=1).
    // (Both rows of a pair are in one bank, so one LUT cannot read both.)
    task ff_pair();
      isa_prog p = small_prog("ff_next_vs_current");
      p.lut(16'h6996, in_row(0), in_row(1), in_row(2), in_row(3), ff(0, 1));         // next ff48
      p.lut(tt_xor(0, 1), ff(0, 1), in_row(1), zero(2), zero(3), comb(0, 6));        // next, d = 1
      p.lut(16'haaaa, ff(0, 0), zero(1), zero(2), zero(3), comb(1, 6));             // current, d = 2
      p.lut(tt_xor(0, 1), ff(0, 1), ff(1, 0), zero(2), zero(3), ff(1, 1));           // ff50 <- next ff48 ^ ff50
      p.edge_();
      p.make_map();
      run_prog(p, 4);           // after each EDGE, last run's next value is the current one
    endtask

    // EDGE right behind a write, and a flip-flop read as the very first instruction of the next
    // run: the write must land before the bank flips and be visible as the new current value.
    task edge_behind_write();
      isa_prog p = small_prog("edge_behind_write");
      p.lut(tt_xor(0, 3), ff(0, 0), zero(1), zero(2), in_row(3), comb(0, 7));       // reads ff48 first
      p.lut(16'h6996, comb(0, 7), in_row(1), ff(2, 0), zero(3), ff(0, 1));           // writes next ff48
      p.edge_();                                                                     // at distance 1
      p.make_map();
      run_prog(p, 5);
    endtask

    task body();
      for (int d = 1; d <= 7; d++)
        for (int k = 0; k < 4; k++) begin
          distance(d, k, 1'b0);
          distance(d, k, 1'b1);
        end
      for (int r = 0; r < 4; r++) all_four(r);
      for (int m = 1; m < 32; m++) priority_(m);
      chain(2);
      chain(5);
      chain(30);
      ff_pair();
      edge_behind_write();
    endtask
  endclass

  class isa_bypass_test extends isa_base_test;
    `uvm_component_utils(isa_bypass_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function isa_vseq_base make_vseq();
      return isa_bypass_vseq::type_id::create("bypass");
    endfunction
  endclass

  // ==========================================================================================
  // isa_short_test: programs shorter than the pipeline
  // ==========================================================================================
  class isa_short_vseq extends isa_vseq_base;
    `uvm_object_utils(isa_short_vseq)
    function new(string name = "isa_short_vseq");
      super.new(name);
    endfunction
    task body();
      isa_prog p;
      p = small_prog("edge_only");
      p.edge_();
      p.make_map();
      run_prog(p, 4);
      p = small_prog("nop_edge");
      p.nop();
      p.edge_();
      p.make_map();
      run_prog(p, 3);
      for (int n = 1; n <= 6; n++) begin
        p = small_prog($sformatf("short_%0d", n));
        for (int i = 0; i < n; i++)
          p.lut(16'h6996 ^ 16'(i * 4099), (i == 0) ? in_row(0) : comb(0, i - 1), in_row(1),
                ff(2, 0), in_row(3, i % 2), (i == n - 1) ? ff(0, 1) : comb(0, i));
        p.edge_();
        p.make_map();
        run_prog(p, 3);
      end
    endtask
  endclass

  class isa_short_test extends isa_base_test;
    `uvm_component_utils(isa_short_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function isa_vseq_base make_vseq();
      return isa_short_vseq::type_id::create("short");
    endfunction
  endclass

  // ==========================================================================================
  // Random tests
  // ==========================================================================================
  class isa_random_test extends isa_base_test;
    `uvm_component_utils(isa_random_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function isa_vseq_base make_vseq();
      isa_random_vseq vs = isa_random_vseq::type_id::create("random");
      vs.n_progs = progs;
      vs.n_runs  = runs;
      return vs;
    endfunction
  endclass

  class isa_hazard_test extends isa_base_test;
    `uvm_component_utils(isa_hazard_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function isa_vseq_base make_vseq();
      isa_random_vseq vs = isa_random_vseq::type_id::create("hazard");
      vs.n_progs    = progs;
      vs.n_runs     = runs;
      vs.min_hazard = 70;
      vs.max_nop    = 5;
      return vs;
    endfunction
  endclass

  class isa_ff_test extends isa_base_test;
    `uvm_component_utils(isa_ff_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function isa_vseq_base make_vseq();
      isa_random_vseq vs = isa_random_vseq::type_id::create("ff");
      vs.n_progs    = progs / 2 + 1;
      vs.n_runs     = 12;
      vs.min_ff_dst = 40;
      return vs;
    endfunction
  endclass

  // ==========================================================================================
  // isa_host_test: the host port and the bank rule, without running much
  // ==========================================================================================
  class isa_host_vseq extends isa_vseq_base;
    `uvm_object_utils(isa_host_vseq)
    function new(string name = "isa_host_vseq");
      super.new(name);
    endfunction
    task body();
      isa_prog  p = small_prog("host_all_rows");
      row_t     f[$];
      row_val_t v[$];
      p.ff_base = 1000;                     // rows 1000..1023 are 12 flip-flop pairs
      p.n_ff    = 12;
      p.edge_();
      p.make_map();
      load(p);
      for (int a = 0; a < ROWS; a++) begin  // every row: comb rows once, pairs on both banks
        f.push_back(fld(a, 1'b0));
        v.push_back(isa_prog::rand_row());
        if (a >= 1000 && a[0] == 1'b0) begin
          f.push_back(fld(a, 1'b1));
          v.push_back(isa_prog::rand_row());
        end
      end
      write(f, v);
      read(f);
      run();                                // EDGE only: the pairs swap roles
      read(f);
      run();
      read(f);
    endtask
  endclass

  class isa_host_test extends isa_base_test;
    `uvm_component_utils(isa_host_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function isa_vseq_base make_vseq();
      return isa_host_vseq::type_id::create("host");
    endfunction
  endclass

  // ==========================================================================================
  // isa_error_test: what the tile does with programs it should never get
  // ==========================================================================================
  class isa_error_vseq extends isa_vseq_base;
    `uvm_object_utils(isa_error_vseq)
    function new(string name = "isa_error_vseq");
      super.new(name);
    endfunction
    task body();
      isa_prog p;
      instr_t  bad;
      // An unknown opcode in the middle: flagged, run as a NOP, the rest still runs.
      // v3 only, and first because the error flag is sticky: a LUT that reads source 1 from
      // bank 2. v3 must flag it; its result is undefined, so its row is not compared. The LUTs
      // around it must still work. (v0 has no bank rule and runs it like any LUT.)
      if (g_banks == 4) begin
        p = small_prog("bank_rule_broken");
        p.lut(16'h6996, in_row(0), in_row(1), in_row(2), in_row(3), comb(0, 0));
        p.lut(16'h6996, in_row(0), in_row(2), in_row(2), in_row(3), comb(3, 7));   // src1 in bank 2
        p.lut(16'haaaa, comb(0, 0), zero(1), zero(2), zero(3), comb(1, 0));
        p.edge_();
        p.make_map();
        foreach (p.check_fields[i])
          if (p.check_fields[i] == comb(3, 7)) begin
            p.check_fields.delete(i);
            break;
          end
        run_prog(p, 1);
      end
      p = small_prog("unknown_opcode");
      p.lut(16'h6996, in_row(0), in_row(1), in_row(2), in_row(3), comb(0, 0));
      bad    = mk_op(OP_NOP);
      bad.op = op_e'(4'h7);
      p.words.push_back(bad);
      p.lut(16'haaaa, comb(0, 0), zero(1), zero(2), zero(3), ff(0, 1));
      p.edge_();
      p.make_map();
      run_prog(p, 2);
      // No EDGE anywhere in program memory: the tile must stop at the last address, flag the
      // error, and not flip the bank. Every slot is a LUT, so the tail still has to drain.
      p = new();
      p.name  = "no_edge";
      p.banks = g_banks;
      if (!p.randomize() with { ff_base == 48; n_ff == 4; n_in == 4; p_nop == 0; p_hazard == 50; })
        `uvm_fatal("RAND", "could not randomize")
      p.build_no_edge(1024);
      run_prog(p, 1);
    endtask
  endclass

  class isa_error_test extends isa_base_test;
    `uvm_component_utils(isa_error_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function isa_vseq_base make_vseq();
      return isa_error_vseq::type_id::create("error");
    endfunction
  endclass

  // ==========================================================================================
  // isa_closure_test: every sequence in one simulation, so the covergroups see everything
  // ==========================================================================================
  class isa_closure_vseq extends isa_vseq_base;
    `uvm_object_utils(isa_closure_vseq)
    int unsigned n_progs = 60;
    function new(string name = "isa_closure_vseq");
      super.new(name);
    endfunction
    task body();
      isa_smoke_vseq  smoke  = isa_smoke_vseq::type_id::create("smoke");
      isa_bypass_vseq bypass = isa_bypass_vseq::type_id::create("bypass");
      isa_short_vseq  short_ = isa_short_vseq::type_id::create("short");
      isa_random_vseq rnd    = isa_random_vseq::type_id::create("random");
      isa_random_vseq haz    = isa_random_vseq::type_id::create("hazard");
      isa_host_vseq   host   = isa_host_vseq::type_id::create("host");
      isa_error_vseq  err    = isa_error_vseq::type_id::create("error");
      rnd.n_progs = n_progs;
      haz.n_progs = n_progs;
      haz.min_hazard = 70;
      haz.max_nop    = 5;
      smoke.start(m_sequencer, this);
      bypass.start(m_sequencer, this);
      short_.start(m_sequencer, this);
      rnd.start(m_sequencer, this);
      haz.start(m_sequencer, this);
      host.start(m_sequencer, this);
      err.start(m_sequencer, this);       // last: the error flag is sticky until reset
    endtask
  endclass

  class isa_closure_test extends isa_base_test;
    `uvm_component_utils(isa_closure_test)
    function new(string name, uvm_component parent);
      super.new(name, parent);
    endfunction
    function isa_vseq_base make_vseq();
      isa_closure_vseq vs = isa_closure_vseq::type_id::create("closure");
      vs.n_progs = progs;
      return vs;
    endfunction
    function void check_phase(uvm_phase phase);
      if (env.cov.cg_raw.get_coverage() < 100.0 || env.cov.cg_instr.get_coverage() < 100.0 ||
          env.cov.cg_run.get_coverage() < 100.0)
        `uvm_error("COVERAGE", "the full set of sequences did not close coverage: see the report")
    endfunction
  endclass

endpackage
