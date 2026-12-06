// The base of every sequence: one run is a reset, a stream (an image, then the plan) and the end
// the firmware reports. run() says what end it expects to the scoreboard, puts the machine in
// reset, drops what is left of the last stream (stream_flush), starts cpu_stream_seq on the
// stream agent's sequencer, releases rst_n and waits until the pin monitor has seen the end, or
// cfg.max_clocks host clocks. It never looks at the pins itself.
class lanesim_vseq_base extends uvm_sequence;
  `uvm_object_utils(lanesim_vseq_base)
  `uvm_declare_p_sequencer(lanesim_vsqr)
  int unsigned seed = 1;                 // the plan's seed for the first run

  function new(string name = "lanesim_vseq_base");
    super.new(name);
  endfunction

  // The image of a file, or a fatal error with the command that makes it.
  function lanesim_image image(string sub);
    lanesim_image img = lanesim_image::type_id::create("img");
    string f = $sformatf("%s/%s/image.hex", p_sequencer.cfg.img_dir, sub);
    if (!img.load(f)) `uvm_fatal("NOIMG", $sformatf("%s not found: run `make ls-images` first", f))
    return img;
  endfunction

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

  // One run: img, then the plan (seed, steps, run_max), with the stream's gaps from cfg. Returns
  // the run's index for same_as and differs_from.
  task run(lanesim_image img, int unsigned plan_seed, int unsigned steps, int unsigned run_max,
           lanesim_expect e, output int idx);
    virtual lanesim_if v = p_sequencer.cfg.vif;
    cpu_stream_seq s = cpu_stream_seq::type_id::create("stream");
    int unsigned   n0;
    longint        clocks = 0;
    s.cfg     = p_sequencer.ccfg;
    s.words   = img.words;
    s.words.push_back(plan_seed);
    s.words.push_back(steps);
    s.words.push_back(run_max);
    s.gap_min = p_sequencer.cfg.gap_min;
    s.gap_max = p_sequencer.cfg.gap_max;
    s.p_gap   = p_sequencer.cfg.p_gap;
    reset();
    p_sequencer.cfg.img = img;
    n0  = p_sequencer.sb.judged;
    idx = p_sequencer.sb.expect_end(e);
    `uvm_info("RUN", $sformatf("run %0d (%s): %s (%0d words), plan seed %0d, %0d steps, run_max %0d, gaps %0d to %0d at %0d%%; expect %s",
                               idx, e.what, img.file, img.words.size(), plan_seed, steps, run_max,
                               s.gap_min, s.gap_max, s.p_gap, e.convert2string()), UVM_LOW)
    fork
      s.start(p_sequencer.stream_sqr);
    join_none
    v.rst_n <= 1'b1;
    while (p_sequencer.sb.judged == n0 && clocks < p_sequencer.cfg.max_clocks) begin
      @(posedge v.host_clk);
      clocks++;
    end
    if (p_sequencer.sb.judged == n0) p_sequencer.sb.timed_out(clocks);
  endtask

  task body();
    int idx;
    run(image($sformatf("acc%0d", p_sequencer.cfg.tiles)), seed, 8, 1, pass("smoke"), idx);
  endtask
endclass
