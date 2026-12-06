// Base test: builds the environment, reads the knobs, runs the test's virtual sequence.
//
//   +WAIT_MIN=n, +WAIT_MAX=n   clocks the bus responder waits before bus_ready
//   +P_WAIT=p                  % of transfers that wait at all
//   +GAP_MIN=n, +GAP_MAX=n     clocks the stream driver leaves in_valid low before each word
//   +P_GAP=p                   % of words with a gap at all
//   +COUNT=n                   the program's work per run, where the test uses it
//   +MAX_CLOCKS=n              a run that has not ended after n clocks is stuck
//   +PROG_DIR=dir              where the hex files are (default build/prog)
class cpu_base_test extends uvm_test;
  `uvm_component_utils(cpu_base_test)
  cpu_env      env;
  cpu_cfg      cfg;
  int unsigned count = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Override to set knobs before the plusargs are read.
  virtual function void set_knobs();
  endfunction

  function void build_phase(uvm_phase phase);
    int unsigned v;
    string       s;
    if (!uvm_config_db #(cpu_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cpu_cfg not set")
    set_knobs();
    if ($value$plusargs("WAIT_MIN=%d", v))   cfg.wait_min   = v;
    if ($value$plusargs("WAIT_MAX=%d", v))   cfg.wait_max   = v;
    if ($value$plusargs("P_WAIT=%d", v))     cfg.p_wait     = v;
    if ($value$plusargs("GAP_MIN=%d", v))    cfg.gap_min    = v;
    if ($value$plusargs("GAP_MAX=%d", v))    cfg.gap_max    = v;
    if ($value$plusargs("P_GAP=%d", v))      cfg.p_gap      = v;
    if ($value$plusargs("MAX_CLOCKS=%d", v)) cfg.max_clocks = v;
    if ($value$plusargs("COUNT=%d", v))      count          = v;
    if ($value$plusargs("PROG_DIR=%s", s))   cfg.prog_dir   = s;
    env = cpu_env::type_id::create("env", this);
  endfunction

  // Override: the virtual sequence this test runs.
  virtual function cpu_vseq_base make_vseq();
    `uvm_fatal("NOSEQ", "this test does not say what to run")
    return null;
  endfunction

  task run_phase(uvm_phase phase);
    cpu_vseq_base vs = make_vseq();
    vs.count = count;
    phase.raise_objection(this);
    `uvm_info("TEST", $sformatf("%s: starting %s", get_type_name(), vs.get_type_name()), UVM_LOW)
    vs.start(env.vsqr);
    repeat (10) @(posedge cfg.vif.clk);
    phase.drop_objection(this);
  endtask
endclass
