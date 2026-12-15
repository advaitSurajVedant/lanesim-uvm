// The sequences of the machine's tests (src/uvm/README.md, Machine, Requirements J2 to J13).
// Every compared run takes a fresh reference copy; a run cut by a reset, or with an image or
// plan the firmware must refuse, is not compared and takes none.

// J2: 64 steps of 1 to 16 simulated cycles, compared (+STEPS=n: n steps). The test sets the
// stream's gaps.
class lanesim_run_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_run_vseq)
  function new(string name = "lanesim_run_vseq");
    super.new(name);
  endfunction
  task body();
    int idx;
    int unsigned steps = p_sequencer.cfg.steps != 0 ? p_sequencer.cfg.steps : 64;
    run(own_image(), seed, steps, 16, compared($sformatf("%0d steps of 1 to 16 cycles", steps)), idx);
  endtask
endclass

// J3: 12 steps of 1 to 256 simulated cycles: every cycle inside a RUN of N is compared
// (+STEPS=n: n steps).
class lanesim_long_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_long_vseq)
  function new(string name = "lanesim_long_vseq");
    super.new(name);
  endfunction
  task body();
    int idx;
    int unsigned steps = p_sequencer.cfg.steps != 0 ? p_sequencer.cfg.steps : 12;
    run(own_image(), seed, steps, 256, compared($sformatf("%0d steps of 1 to 256 cycles", steps)), idx);
  endtask
endclass

// J4: the same stream three times, a reset before each, each on a fresh reference. Run 0 back to
// back; run 1 the same image and plan with gaps of 1 to 200 clocks before 30 % of the words: the
// same value; run 2 another seed, with the same gaps: another value. The RAM is not reloaded.
class lanesim_again_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_again_vseq)
  function new(string name = "lanesim_again_vseq");
    super.new(name);
  endfunction
  task body();
    lanesim_image  img = own_image();
    lanesim_expect e;
    int            first, idx;
    p_sequencer.cfg.p_gap = 0;
    run(img, seed, 8, 4, compared("back to back"), first);
    p_sequencer.cfg.gap_min = 1;
    p_sequencer.cfg.gap_max = 200;
    p_sequencer.cfg.p_gap   = 30;
    e = compared("again, with gaps");
    e.same_as = first;
    run(img, seed, 8, 4, e, idx);
    e = compared("another seed");
    e.differs_from = first;
    run(img, seed + 1, 8, 4, e, idx);
  endtask
endclass

// J5: images and plans the firmware must refuse, then the good image, compared. The image of the
// other tile count has another tile count in its sizes word: refused before its first LOAD
// (code 1, detail 2). It stays first, as before the sizes word, so the runs after it are the same.
class lanesim_image_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_image_vseq)
  function new(string name = "lanesim_image_vseq");
    super.new(name);
  endfunction
  task body();
    lanesim_image good  = own_image();
    string        other = p_sequencer.cfg.tiles == 2 ? "acc3" : "acc2";
    int           idx;
    run(image(other), seed, 8, 1, fail($sformatf("the %s image", other), 1, 2), idx);
    run(good.flipped(3, 0), seed, 8, 1, fail("one bit flipped", 1, 8), idx);
    run(good, seed, 0, 1, fail("steps = 0", 2, 2), idx);
    run(good, seed, 8, 3, fail("run_max = 3", 2, 3), idx);
    run(good, seed, 8, 4, compared("the good image after"), idx);
  endtask
endclass

// J6: a reset in the stream, in a LOAD, with a RUN in flight and with READs in flight; each cut
// run is followed by a compared run. The cut points are read from what the monitors have shown
// (the coverage's words taken, the scoreboard's commands and results to come), never the pins.
class lanesim_reset_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_reset_vseq)
  function new(string name = "lanesim_reset_vseq");
    super.new(name);
  endfunction

  // Starts a run that a reset will cut, and returns once it reaches the point `kind`:
  // 0 in the stream (3 words taken, no command yet), 1 in a LOAD (10 commands), 2 a RUN in
  // flight, 3 READs in flight (a READ result to come).
  task cut_at(lanesim_image img, int unsigned plan_seed, int unsigned run_max, int kind, string what);
    lanesim_scoreboard sb = p_sequencer.sb;
    virtual lanesim_if v  = p_sequencer.cfg.vif;
    longint            clocks = 0;
    bit                there  = 1'b0;
    int                idx;
    begin_run(img, plan_seed, 8, run_max, cut(what), idx);
    while (!there && clocks < p_sequencer.cfg.max_clocks) begin
      @(posedge v.host_clk);
      clocks++;
      case (kind)
        0:       there = sb.takes >= 3 && sb.n_cmd == 0;
        1:       there = sb.n_cmd >= 10;
        2:       there = sb.pending.size() > 0 && sb.pending[0] == -1;
        default: there = sb.pending.size() > 0 && sb.pending[0] != -1;
      endcase
    end
    if (!there) `uvm_error("CUT", $sformatf("%s: the run never got there in %0d host clocks", what, clocks))
    else `uvm_info("CUT", $sformatf("%s: reset after %0d host clocks, %0d commands, %0d results to come",
                                    what, clocks, sb.n_cmd, sb.pending.size()), UVM_LOW)
  endtask

  task body();
    lanesim_image img = own_image();
    int           idx;
    cut_at(img, seed, 4, 0, "cut in the stream");
    run(img, seed, 8, 4, compared("after a reset in the stream"), idx);
    cut_at(img, seed, 4, 1, "cut in a LOAD");
    run(img, seed + 1, 8, 4, compared("after a reset in a LOAD"), idx);
    cut_at(img, seed, 128, 2, "cut with a RUN in flight");
    run(img, seed + 2, 8, 4, compared("after a reset with a RUN in flight"), idx);
    cut_at(img, seed, 4, 3, "cut with READs in flight");
    run(img, seed + 3, 8, 4, compared("after a reset with READs in flight"), idx);
  endtask
endclass

// J7: f_host : f_cluster 1:1, 1:3 and 3:1 (host and cluster periods 10:10, 30:10 and 10:30 ns),
// a compared run each. The periods change while the machine is in reset.
class lanesim_ratio_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_ratio_vseq)
  function new(string name = "lanesim_ratio_vseq");
    super.new(name);
  endfunction
  task body();
    virtual lanesim_if v = p_sequencer.cfg.vif;
    real host[3]    = '{10.0, 30.0, 10.0};
    real cluster[3] = '{10.0, 10.0, 30.0};
    string what[3]  = '{"1:1", "1:3", "3:1"};
    int idx;
    for (int k = 0; k < 3; k++) begin
      reset();
      v.host_ns    = host[k];
      v.cluster_ns = cluster[k];
      run(own_image(), seed + k, 8, 8, compared($sformatf("f_host : f_cluster %s", what[k])), idx);
    end
  endtask
endclass

// J8: the image of acc_checked around the accumulator with a planted bug (accbug2), compared:
// the machine must agree with the reference, and the design's check fires at the step the
// reference says (code 4).
class lanesim_design_bug_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_design_bug_vseq)
  function new(string name = "lanesim_design_bug_vseq");
    super.new(name);
  endfunction
  task body();
    int idx;
    run(own_image(), seed, 16, 4, compared("acc_bug, 16 steps of 1 to 4 cycles"), idx);
  endtask
endclass

// J11: a real tile raises error. For every tile k (from first_tile) and each cause, the build's
// image with one instruction of tile k's program, before its EDGE, made bad and the sum made right
// again (lanesim_image::with_instr): the firmware loads it, its first RUN comes back with error =
// 1, and it must end with fail, code 3, detail 1 (src/fw/README.md, Reports), with tile k, and only
// it, in error. Not compared. Then the good image, compared: the reload overwrites the bad word.
//   cause 0  an unknown opcode (3 to 15) in place of any instruction before EDGE
//   cause 1  a LUT with source k outside memory bank k (addr[2:1] of one source changed)
class lanesim_error_tile_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_error_tile_vseq)
  int unsigned first_tile = 0;
  bit          good_after = 1'b1;          // end with the good image, compared

  function new(string name = "lanesim_error_tile_vseq");
    super.new(name);
  endfunction

  // Instruction i of tile t with the cause planted; i random before the first EDGE (for cause 1 a
  // LUT). Instruction bits: op [IW-1:IW-4] (74:71); source k's addr[2:1] at
  // [RW k + RW + 2 : RW k + RW + 1] (11k+13 : 11k+12).
  function logic [IW-1:0] bad_word(lanesim_image img, int unsigned t, int unsigned cause,
                                        output int unsigned i);
    int unsigned cand [$];
    logic [IW-1:0] w;
    int unsigned k;
    foreach (img.prog[t][a]) begin
      if (img.prog[t][a][IW-1:IW-4] == 4'h2) break;                    // EDGE
      if (cause == 0 || img.prog[t][a][IW-1:IW-4] == 4'h1) cand.push_back(a);
    end
    if (cand.size() == 0) `uvm_fatal("TILE_ERROR", $sformatf("tile %0d has no instruction for cause %0d", t, cause))
    i = cand[$urandom_range(cand.size() - 1)];
    w = img.prog[t][i];
    if (cause == 0) w[IW-1:IW-4] = 4'($urandom_range(15, 3));
    else begin
      k = $urandom_range(3);
      w[RW * k + RW + 1 +: 2] = 2'(k + $urandom_range(3, 1));
    end
    return w;
  endfunction

  // One run of the image with tile t's cause planted: code 3 at step 1, tile t in error.
  task bad_run(lanesim_image good, int unsigned t, int unsigned cause);
    int unsigned   i;
    logic [IW-1:0] w = bad_word(good, t, cause, i);
    string         why = cause == 0 ? "unknown opcode" : "LUT source outside its memory bank";
    lanesim_expect e   = fail($sformatf("tile %0d, %s", t, why), 3, 1);
    int            idx;
    e.tiles = 1 << t;
    run(good.with_instr(t, i, w), seed, 8, 1, e, idx);
  endtask

  task body();
    lanesim_image good = own_image();
    int           idx;
    for (int unsigned t = first_tile; t < p_sequencer.cfg.tiles; t++)
      for (int unsigned cause = 0; cause < 2; cause++) bad_run(good, t, cause);
    if (good_after) run(good, seed, 8, 4, compared("the good image after"), idx);
  endtask
endclass

// J13: the firmware's accept rule (src/fw/README.md, What it does). The build's image with its
// sizes word changed and the sum made right again (lanesim_image::with_sizes), one case each:
//   0  another tile count (the machine's + 1)      1  another AW (the machine's + 1)
//   2  the program depth's log2 the machine's + 1  3  the table depth's log2 the machine's + 1
//   4  one bit outside the four fields set, chosen at random
// Each must end with code 1, detail 2, with no command sent (K1, K4). Not compared. Then the good
// image, compared: its depths are below the machine's, and the firmware takes it.
class lanesim_sizes_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_sizes_vseq)
  localparam int N_CASES = 5;

  function new(string name = "lanesim_sizes_vseq");
    super.new(name);
  endfunction

  static function string case_name(int c);
    case (c)
      0:       return "sizes word: another tile count";
      1:       return "sizes word: another AW";
      2:       return "sizes word: a program deeper than the machine's";
      3:       return "sizes word: a table deeper than the machine's";
      default: return "sizes word: a reserved bit set";
    endcase
  endfunction

  // The image good with the sizes word of case c on a machine of `tiles` tiles.
  function lanesim_image bad_image(lanesim_image good, int unsigned tiles, int c);
    logic [31:0] m = lanesim_plan::machine_sizes(tiles);
    logic [31:0] w = good.sizes;
    logic [31:0] used = '0;
    int unsigned free[$];
    case (c)
      0: w[SZ_TILES +: SZ_TILES_W] = m[SZ_TILES +: SZ_TILES_W] + 1;
      1: w[SZ_AW +: SZ_AW_W]       = m[SZ_AW +: SZ_AW_W] + 1;
      2: w[SZ_PROG +: SZ_LOG_W]    = m[SZ_PROG +: SZ_LOG_W] + 1;
      3: w[SZ_XCHG +: SZ_LOG_W]    = m[SZ_XCHG +: SZ_LOG_W] + 1;
      default: begin
        used[SZ_TILES +: SZ_TILES_W] = '1;
        used[SZ_AW +: SZ_AW_W]       = '1;
        used[SZ_PROG +: SZ_LOG_W]    = '1;
        used[SZ_XCHG +: SZ_LOG_W]    = '1;
        for (int b = 0; b < 32; b++) if (!used[b]) free.push_back(b);
        w[free[$urandom_range(free.size() - 1)]] = 1'b1;
      end
    endcase
    if (lanesim_plan::sizes_case(w, m) != c)
      `uvm_fatal("SIZES", $sformatf("%s: sizes word %h on a machine of %h is case %0d", case_name(c), w, m,
                                    lanesim_plan::sizes_case(w, m)))
    return good.with_sizes(w);
  endfunction

  task body();
    lanesim_image good = own_image();
    int           idx;
    for (int c = 0; c < N_CASES; c++)
      run(bad_image(good, p_sequencer.cfg.tiles, c), seed, 8, 1, fail(case_name(c), 1, 2), idx);
    run(good, seed, 8, 4, compared("the good image after"), idx);
  endtask
endclass

// J9: every bin of the coverage model in one simulation, 2 compared runs. A pass (1 step of 1
// cycle); codes 1, 2 and 3; a reset of each of the 4 kinds, each cutting a run whose first RUN
// has the N the run_n group needs; code 3 from tile 0's error (J11's first run); then a run of 12 steps of 1 to 128 cycles with gaps of 1 to 10
// clocks before 30 % of the words (code 4 on accbug2); last the 5 refused sizes words of J13.
class lanesim_closure_vseq extends lanesim_reset_vseq;
  `uvm_object_utils(lanesim_closure_vseq)
  function new(string name = "lanesim_closure_vseq");
    super.new(name);
  endfunction

  task body();
    lanesim_image           img   = own_image();
    string                  other = p_sequencer.cfg.tiles == 2 ? "acc3" : "acc2";
    lanesim_error_tile_vseq terr  = lanesim_error_tile_vseq::type_id::create("terr");
    lanesim_sizes_vseq      sz    = lanesim_sizes_vseq::type_id::create("sz");
    int                     idx;
    terr.seed = seed;
    terr.set_sequencer(m_sequencer);
    run(img, seed, 1, 1, compared("1 step of 1 cycle"), idx);
    cut_at(img, seed, 4, 0, "cut in the stream");
    run(img.flipped(3, 0), seed, 8, 1, fail("one bit flipped", 1, 8), idx);
    cut_at(img, seed, 4, 1, "cut in a LOAD");
    run(img, seed, 0, 1, fail("steps = 0", 2, 2), idx);
    cut_at(img, seed_for(img, seed, 128, 100, 128), 128, 2, "cut with a RUN of 100 or more in flight");
    run(image(other), seed, 8, 1, fail($sformatf("the %s image", other), 1, 2), idx);
    cut_at(img, seed_for(img, seed, 128, 10, 99), 128, 3, "cut with READs in flight after a RUN of 10 to 99");
    terr.bad_run(img, 0, 0);
    p_sequencer.cfg.gap_min = 1;
    p_sequencer.cfg.gap_max = 10;
    p_sequencer.cfg.p_gap   = 30;
    run(img, seed_for(img, seed, 128, 2, 9), 12, 128, compared("12 steps of 1 to 128 cycles, gaps"), idx);
    p_sequencer.cfg.p_gap = 0;
    for (int c = 0; c < lanesim_sizes_vseq::N_CASES; c++)
      run(sz.bad_image(img, p_sequencer.cfg.tiles, c), seed, 8, 1,
          fail(lanesim_sizes_vseq::case_name(c), 1, 2), idx);
  endtask
endclass

// J10: a program of one illegal instruction in place of the firmware (+FW=build/fw/ls_fault.hex):
// fault rises, done does not. Twice, so fault also falls at the reset between.
class lanesim_fault_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_fault_vseq)
  function new(string name = "lanesim_fault_vseq");
    super.new(name);
  endfunction
  task body();
    int idx;
    for (int k = 0; k < 2; k++) begin             // twice: fault falls at the reset between
      lanesim_expect e = pass(k == 0 ? string'("a trap") : string'("a trap, after a reset"));
      e.fault = 1'b1;
      run(own_image(), seed, 8, 1, e, idx);
    end
  endtask
endclass

// J12: the program ls_mirror.S in place of the firmware (+FW=build/fw/ls_mirror.hex): it WRITEs
// and READs a row through hostlink_regs' registers mirrored at 0x8000_0000 + 2^k, k = 5 to 30, and
// writes the sum of the words it took to VALUE. Not compared: the end must be pass with the sum of
// the words written (lo = 2^k, hi = 2^k ^ 5A5A5A5A), computed here with the firmware's sum. It sets
// VALUE to all ones first, so the bits that are 0 in the sum fall before done. Twice, so the bits
// that are 1 fall at the reset between.
class lanesim_mirror_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_mirror_vseq)
  function new(string name = "lanesim_mirror_vseq");
    super.new(name);
  endfunction
  task body();
    lanesim_expect e = pass("registers mirrored at 2^5 to 2^30");
    logic [31:0]   s = '0;
    int            idx;
    for (int k = 5; k <= 30; k++) begin
      logic [31:0] lo = 32'(1) << k;
      s = (s << 5) + (s >> 27) + lo;
      s = (s << 5) + (s >> 27) + (lo ^ 32'h5A5A5A5A);
    end
    e.has_value = 1'b1;
    e.value     = s;
    e.tiles     = 0;
    run(own_image(), seed, 8, 1, e, idx);
    e = pass("the same after a reset (VALUE falls to 0 between)");   // bit 8 of the sum is 1
    e.has_value = 1'b1;
    e.value     = s;
    e.tiles     = 0;
    run(own_image(), seed, 8, 1, e, idx);
  endtask
endclass

// make perf: a run of 16 steps of 1 cycle, then one RUN of 100 (1 step, run_max 128, the first
// seed from +SEED whose N is 100), both compared. The test sets the clock periods.
class lanesim_perf_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_perf_vseq)
  function new(string name = "lanesim_perf_vseq");
    super.new(name);
  endfunction
  task body();
    lanesim_image img = own_image();
    int           idx;
    run(img, seed, 16, 1, compared("16 steps of 1 cycle"), idx);
    run(img, seed_for(img, seed, 128, 100, 100), 1, 128, compared("one RUN of 100"), idx);
    reset();
  endtask
endclass
