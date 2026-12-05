// Base test: the tile's acc_base_test (lane stimulus, acc_coverage) on the system's environment.
// It makes each lane's stimulus, runs the test's sequence on the controller's sequencer, waits
// until every result is back, all under a watchdog: if no command, result or done moves for
// +WATCHDOG_US microseconds, the test reports the link stuck and ends, so the scoreboard counts
// what was lost.
//
//   +CYCLES=n      simulated cycles (the test's sequence divides them)    +SEED=n   lane seeds
//   +STALL=p       % chance per host clock that the host stops taking results
//   +STALL_MAX=n   longest such stop, host clocks
//   +GAP=p         % of commands the controller sends after a gap         +GAP_MAX=n  longest gap
//   +RUN_MIN=n, +RUN_MAX=n   N of the RUN per simulated cycle
//   +HOST_NS, +CLUSTER_NS, +PHASE_NS: the clocks, read by tb_system_top
class system_base_test extends acc_base_test;
  `uvm_component_utils(system_base_test)
  system_cfg   scfg;
  hostlink_cfg hcfg;
  int unsigned watchdog_us = 500;
  bit          need_full_cov = 1'b0;   // the closure test fails below 100%

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Override to set knobs before the plusargs are read.
  virtual function void set_knobs();
  endfunction

  // Override: the sequence this test runs.
  virtual function system_vseq_base make_vseq();
    return system_vseq_base::type_id::create("vseq");
  endfunction

  // Default: the 8 lane tests of the accumulator, 8 lanes each.
  function lane_stim make_stim(int lane);
    return stim_by_index(lane / 8);
  endfunction

  function void build_phase(uvm_phase phase);
    int unsigned v;
    cycle_item::type_id::set_type_override(system_cycle_item::get_type());
    super.build_phase(phase);
    if (!uvm_config_db #(system_cfg)::get(this, "", "scfg", scfg))  `uvm_fatal("NOCFG", "system_cfg not set")
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", hcfg)) `uvm_fatal("NOCFG", "hostlink_cfg not set")
    set_knobs();
    if ($value$plusargs("STALL=%d", v))       hcfg.p_stall   = v;
    if ($value$plusargs("STALL_MAX=%d", v))   hcfg.stall_max = v;
    if ($value$plusargs("GAP=%d", v))         scfg.p_gap     = v;
    if ($value$plusargs("GAP_MAX=%d", v))     scfg.gap_max   = v;
    if ($value$plusargs("RUN_MIN=%d", v))     scfg.run_n_min = v;
    if ($value$plusargs("RUN_MAX=%d", v))     scfg.run_n_max = v;
    if ($value$plusargs("WATCHDOG_US=%d", v)) watchdog_us    = v;
  endfunction

  task run_phase(uvm_phase phase);
    system_vseq_base vs = make_vseq();
    phase.raise_objection(this);
    for (int i = 0; i < LANES; i++) begin      // as lanes_base_test seeds them
      stims[i] = make_stim(i);
      stims[i].seed = seed * 1000003 + i * 7919 + 1;
      if (stims[i].seed == 0) stims[i].seed = 1;
    end
    env.sb.stims  = stims;
    env.sqr.stims = stims;
    vs.n_cycles   = n_cycles;
    `uvm_info("TEST", $sformatf("%s: %s, %0d cycles, %0d lanes, seed %0d, lanes run: %s", get_type_name(),
                                vs.get_type_name(), n_cycles, LANES, seed, lane_summary()), UVM_LOW)
    fork
      begin
        vs.start(env.sqr);
        env.drv.wait_idle();
      end
      watchdog();
    join_any
    disable fork;
    #100;
    phase.drop_objection(this);
  endtask

  task watchdog();
    longint unsigned last = 0, now;
    int unsigned     idle = 0;
    forever begin
      #1000;                                 // 1 us
      now = env.drv.progress + env.perf.dones;
      if (now != last) idle = 0;
      else if (++idle >= watchdog_us) begin
        `uvm_error("WATCHDOG", $sformatf("nothing moved for %0d us: the link is stuck with %0d result(s) expected",
                                         watchdog_us, env.drv.exp_q.size()))
        return;
      end
      last = now;
    end
  endtask

  function void report_phase(uvm_phase phase);
    super.report_phase(phase);
    if (need_full_cov && env.cov.total() < 100.0)
      `uvm_error("COVERAGE", $sformatf("coverage is %0.1f%%; this test must reach 100%%", env.cov.total()))
  endfunction
endclass
