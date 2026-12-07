// Base test: builds the environment, reads the knobs, runs the test's sequence on the virtual
// sequencer. Each run inside the sequence has its own limit in host clocks.
//
//   +SEED=n          the plan's seed (default 1)          +MAX_CLOCKS=n   host clocks per run
//   +GAP=p, +GAP_MIN=n, +GAP_MAX=n   the stream's gaps    +IMG_DIR=dir    the images (build)
//   +SETTLE=n        cluster clocks before rows are read  +MAX_MSGS=n     messages per check (10)
//   +STEPS=n         steps of ls_run_test and ls_long_test (default 64 and 12)
//   +HOST_NS, +CLUSTER_NS, +PHASE_NS, +FW: read by tb_lanesim_top
class lanesim_base_test extends uvm_test;
  `uvm_component_utils(lanesim_base_test)
  lanesim_env env;
  lanesim_cfg cfg;
  int unsigned seed = 1;
  bit          need_full_cov = 1'b0;   // ls_closure_test fails below 100 %

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Override to set knobs before the plusargs are read.
  virtual function void set_knobs();
  endfunction

  // Override: the sequence this test runs.
  virtual function lanesim_vseq_base make_vseq();
    return lanesim_vseq_base::type_id::create("vseq");
  endfunction

  function void build_phase(uvm_phase phase);
    int unsigned v;
    string       s;
    super.build_phase(phase);
    if (!uvm_config_db #(lanesim_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "lanesim_cfg not set")
    set_knobs();
    if ($value$plusargs("SEED=%d", v))       seed           = v;
    if ($value$plusargs("GAP=%d", v))        cfg.p_gap      = v;
    if ($value$plusargs("GAP_MIN=%d", v))    cfg.gap_min    = v;
    if ($value$plusargs("GAP_MAX=%d", v))    cfg.gap_max    = v;
    if ($value$plusargs("MAX_CLOCKS=%d", v)) cfg.max_clocks = v;
    if ($value$plusargs("IMG_DIR=%s", s))    cfg.img_dir    = s;
    if ($value$plusargs("SETTLE=%d", v))     cfg.settle     = v;
    if ($value$plusargs("MAX_MSGS=%d", v))   cfg.max_msgs   = v;
    if ($value$plusargs("STEPS=%d", v))      cfg.steps      = v;
    env = lanesim_env::type_id::create("env", this);
  endfunction

  task run_phase(uvm_phase phase);
    lanesim_vseq_base vs = make_vseq();
    phase.raise_objection(this);
    vs.seed = seed;
    `uvm_info("TEST", $sformatf("%s: %s, %0d tiles, plan seed %0d", get_type_name(), vs.get_type_name(),
                                cfg.tiles, seed), UVM_LOW)
    vs.start(env.vsqr);
    #100;
    phase.drop_objection(this);
  endtask

  function void check_phase(uvm_phase phase);
    if (need_full_cov && env.cov.total() < 100.0)
      `uvm_error("COVERAGE", $sformatf("coverage is %0.1f%%; this test must reach 100%%", env.cov.total()))
  endfunction
endclass
