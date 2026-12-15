// The base of every sequence. One run is a reset, a stream (an image, then the plan) and the end
// the firmware reports. run():
//   1. puts the machine in reset and drops what is left of the last stream (stream_flush);
//   2. for a compared run, makes the plan model and plays it on a fresh reference copy
//      (lanesim_ref_seq on the reference sequencer), to its end, while the machine is in reset;
//   3. states the run to the scoreboard (start_run), which takes the expected end from the plan
//      model and the reference;
//   4. starts cpu_stream_seq on the stream agent's sequencer, releases rst_n and waits until the
//      scoreboard has judged the end, or cfg.max_clocks host clocks.
// It never looks at the pins itself. begin_run() does steps 1 to 4 without the wait, for a run that a
// reset will cut.
class lanesim_vseq_base extends uvm_sequence;
  `uvm_object_utils(lanesim_vseq_base)
  `uvm_declare_p_sequencer(lanesim_vsqr)
  int unsigned seed = 1;                 // the plan's seed for the first run

  function new(string name = "lanesim_vseq_base");
    super.new(name);
  endfunction

  // The image of a build's design ("acc2", "acc3", "accbug2"), or a fatal error with the command
  // that makes it.
  function lanesim_image image(string sub);
    lanesim_image img = lanesim_image::type_id::create("img");
    string f = $sformatf("%s/%s/image.hex", p_sequencer.cfg.img_dir, sub);
    if (!img.load(f)) `uvm_fatal("NOIMG", $sformatf("%s not found: run `make ls-images` first", f))
    return img;
  endfunction

  // The image of the build's design.
  function lanesim_image own_image();
    return image(p_sequencer.cfg.dname);
  endfunction

  // A compared run: K0 to K5; the scoreboard fills in the end.
  function lanesim_expect compared(string what);
    lanesim_expect e = lanesim_expect::type_id::create("e");
    e.what     = what;
    e.compared = 1'b1;
    return e;
  endfunction

  // Not compared: the pins only.
  function lanesim_expect pass(string what);
    lanesim_expect e = lanesim_expect::type_id::create("e");
    e.what = what;
    return e;
  endfunction

  function lanesim_expect fail(string what, int unsigned code, int detail = -1);
    lanesim_expect e = lanesim_expect::type_id::create("e");
    e.what   = what;
    e.pass   = 1'b0;
    e.code   = code;
    e.detail = detail;
    return e;
  endfunction

  // A run a reset will cut: not compared, no end.
  function lanesim_expect cut(string what);
    lanesim_expect e = lanesim_expect::type_id::create("e");
    e.what = what;
    e.cut  = 1'b1;
    return e;
  endfunction

  task reset();
    virtual lanesim_if v = p_sequencer.cfg.vif;
    real hold = 5.0 * (v.host_ns > v.cluster_ns ? v.host_ns : v.cluster_ns);
    @(negedge v.host_clk);
    v.rst_n <= 1'b0;
    p_sequencer.ccfg.stream_flush = 1'b1;
    do @(negedge v.host_clk); while (cpu_stream_seq::running != 0);
    #(hold);
    @(negedge v.host_clk);
    p_sequencer.ccfg.stream_flush = 1'b0;
  endtask

  // Steps 1 to 4 of a run, without the wait. Returns the run's index.
  task begin_run(lanesim_image img, int unsigned plan_seed, int unsigned steps, int unsigned run_max,
             lanesim_expect e, output int idx);
    virtual lanesim_if v = p_sequencer.cfg.vif;
    cpu_stream_seq s = cpu_stream_seq::type_id::create("stream");
    s.cfg     = p_sequencer.ccfg;
    s.words   = img.words;
    s.words.push_back(plan_seed);
    s.words.push_back(steps);
    s.words.push_back(run_max);
    s.gap_min = p_sequencer.cfg.gap_min;
    s.gap_max = p_sequencer.cfg.gap_max;
    s.p_gap   = p_sequencer.cfg.p_gap;
    reset();
    if (e.compared) begin
      lanesim_ref_seq r = lanesim_ref_seq::type_id::create("ref");
      if (lanesim_plan::bad_plan(steps, run_max) != 0 || !img.ok ||
          lanesim_plan::bad_sizes(img.sizes, lanesim_plan::machine_sizes(p_sequencer.cfg.tiles)) != 0)
        `uvm_fatal("RUN", $sformatf("%s: a refused image or plan cannot be compared", e.what))
      e.plan = lanesim_plan::type_id::create("plan");
      e.plan.make(img, plan_seed, steps, run_max);
      e.copy = p_sequencer.next_copy++;
      if (e.copy >= p_sequencer.cfg.ref_vif.size())
        `uvm_fatal("REF_COPIES", $sformatf("%s needs reference copy %0d, the build has %0d: build with +define+LANESIM_REF_COPIES=%0d",
                                           e.what, e.copy, p_sequencer.cfg.ref_vif.size(), e.copy + 1))
      r.plan = e.plan;
      r.copy = e.copy;
      r.start(p_sequencer.ref_sqr);
    end
    p_sequencer.cfg.img = img;
    idx = p_sequencer.sb.start_run(e);
    `uvm_info("RUN", $sformatf("run %0d (%s): %s (%0d words), plan seed %0d, %0d steps, run_max %0d, gaps %0d to %0d at %0d%%; %s%s",
                               idx, e.what, img.file, img.words.size(), plan_seed, steps, run_max,
                               s.gap_min, s.gap_max, s.p_gap,
                               e.compared ? $sformatf("compared on reference copy %0d, ", e.copy) : "",
                               $sformatf("expect %s", e.convert2string())), UVM_LOW)
    fork
      s.start(p_sequencer.stream_sqr);
    join_none
    v.rst_n <= 1'b1;
  endtask

  // One run, to its end: img, then the plan (seed, steps, run_max), with the stream's gaps from
  // cfg. Returns the run's index for same_as and differs_from.
  task run(lanesim_image img, int unsigned plan_seed, int unsigned steps, int unsigned run_max,
           lanesim_expect e, output int idx);
    virtual lanesim_if v = p_sequencer.cfg.vif;
    int unsigned n0 = p_sequencer.sb.judged;
    longint      clocks = 0;
    begin_run(img, plan_seed, steps, run_max, e, idx);
    while (p_sequencer.sb.judged == n0 && clocks < p_sequencer.cfg.max_clocks) begin
      @(posedge v.host_clk);
      clocks++;
    end
    if (p_sequencer.sb.judged == n0) p_sequencer.sb.timed_out(clocks);
  endtask

  // The first seed from s whose step 1 has N in [lo, hi] with run_max rm.
  function int unsigned seed_for(lanesim_image img, int unsigned s, int unsigned rm, int unsigned lo, int unsigned hi);
    lanesim_plan p = lanesim_plan::type_id::create("p");
    for (int unsigned k = s; k < s + 10000; k++) begin
      p.make(img, k, 1, rm);
      if (p.n[0] >= lo && p.n[0] <= hi) return k;
    end
    `uvm_fatal("SEED", $sformatf("no seed from %0d gives N in %0d to %0d", s, lo, hi))
    return s;
  endfunction

  // J1: the image of the build's design, 8 steps of 1 cycle, compared.
  task body();
    int idx;
    run(own_image(), seed, 8, 1, compared("smoke"), idx);
  endtask
endclass
