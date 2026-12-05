// Base test: builds the environment, reads the knobs, runs the test's virtual sequence under a
// watchdog. If no command, port action or result moves for +WATCHDOG_US microseconds, the test
// reports the link stuck and ends, so the scoreboard can count what was lost.
//
//   +CMDS=n        commands per random phase        +TILES=n       tiles in the cluster model
//   +RUN_MIN=n     shortest run, cluster clocks     +RUN_MAX=n     longest run
//   +STALL=p       % chance per host clock that the host stops taking results
//   +STALL_MAX=n   longest such stall, host clocks
//   +HOST_NS, +CLUSTER_NS, +PHASE_NS: the clocks, read by tb_hostlink_top
class hostlink_base_test extends uvm_test;
  `uvm_component_utils(hostlink_base_test)
  hostlink_env env;
  hostlink_cfg cfg;
  int unsigned cmds        = 1000;
  int unsigned watchdog_us = 100;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Override to set knobs before the plusargs are read.
  virtual function void set_knobs();
  endfunction

  function void build_phase(uvm_phase phase);
    int unsigned v;
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "hostlink_cfg not set")
    set_knobs();
    if ($value$plusargs("CMDS=%d", v))        cmds          = v;
    if ($value$plusargs("TILES=%d", v))       cfg.tiles     = v;
    if ($value$plusargs("RUN_MIN=%d", v))     cfg.run_min   = v;
    if ($value$plusargs("RUN_MAX=%d", v))     cfg.run_max   = v;
    if ($value$plusargs("STALL=%d", v))       cfg.p_stall   = v;
    if ($value$plusargs("STALL_MAX=%d", v))   cfg.stall_max = v;
    if ($value$plusargs("WATCHDOG_US=%d", v)) watchdog_us   = v;
    env = hostlink_env::type_id::create("env", this);
  endfunction

  // Override: the virtual sequence this test runs.
  virtual function hostlink_vseq_base make_vseq();
    `uvm_fatal("NOSEQ", "this test does not say what to run")
    return null;
  endfunction

  task run_phase(uvm_phase phase);
    hostlink_vseq_base vs = make_vseq();
    vs.n_cmds = cmds;
    phase.raise_objection(this);
    wait (cfg.vif.rst_n === 1'b1);
    repeat (4) @(posedge cfg.vif.host_clk);
    `uvm_info("TEST", $sformatf("%s: starting %s", get_type_name(), vs.get_type_name()), UVM_LOW)
    fork
      vs.start(env.vsqr);
      watchdog();
    join_any
    disable fork;
    #100;
    phase.drop_objection(this);
  endtask

  task watchdog();
    longint unsigned last = env.sb.progress;
    int unsigned     idle = 0;
    forever begin
      #1000;                              // 1 us
      if (env.sb.progress != last) idle = 0;
      else if (++idle >= watchdog_us) begin
        `uvm_error("WATCHDOG", $sformatf("nothing moved for %0d us: the link is stuck with %0d word(s) expected",
                                         watchdog_us, env.sb.outstanding()))
        return;
      end
      last = env.sb.progress;
    end
  endtask
endclass
