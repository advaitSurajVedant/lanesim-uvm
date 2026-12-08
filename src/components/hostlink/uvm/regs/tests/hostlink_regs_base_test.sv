// Base test of the register front-end level: the link level's base test with this level's
// environment (by factory override) and knobs.
//
// A second watchdog for a test that has already failed. The link level's watchdog counts
// commands, port actions and results, so a cluster that keeps running counts as moving. Under a
// planted bug the wires can carry a RUN of up to 2^32 - 1 cycles that the program never asked
// for (a store that landed in the wrong register): the cluster model then runs for hours and the
// program waits for its result. So once an error has been reported, a bus that ends no transfer
// for +WATCHDOG_US microseconds ends the test the same way. A passing test is never touched.
//
//   +BUS_GAP_MIN=n, +BUS_GAP_MAX=n   host clocks with bus_valid low before each transfer
//   +UNREAD=n                        results the program leaves unread, at most 24
//   and the link level's knobs (hostlink_base_test)
class hostlink_regs_base_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_regs_base_test)
  hostlink_regs_cfg rcfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    hostlink_cfg c;
    int unsigned v;
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", c) || !$cast(rcfg, c))
      `uvm_fatal("NOCFG", "hostlink_regs_cfg not set")
    hostlink_env::type_id::set_type_override(hostlink_regs_env::get_type());
    super.build_phase(phase);                   // set_knobs, the link level's plusargs, the env
    if ($value$plusargs("BUS_GAP_MIN=%d", v)) rcfg.bus_gap_min = v;
    if ($value$plusargs("BUS_GAP_MAX=%d", v)) rcfg.bus_gap_max = v;
    if ($value$plusargs("UNREAD=%d", v))      rcfg.unread      = v;
    if (rcfg.bus_gap_max < rcfg.bus_gap_min) rcfg.bus_gap_max = rcfg.bus_gap_min;
  endfunction

  task run_phase(uvm_phase phase);
    fork
      super.run_phase(phase);
      stuck_after_error(phase);
    join_any
    disable fork;
  endtask

  // Returns only when an error has been reported and then no bus transfer ended for
  // watchdog_us microseconds; then reports the bus stuck and ends the run phase.
  task stuck_after_error(uvm_phase phase);
    uvm_report_server srv = uvm_report_server::get_server();
    int unsigned      last = 0, idle = 0;
    forever begin
      #1000;                              // 1 us
      if (srv.get_severity_count(UVM_ERROR) == 0 || rsb().xfers != last) idle = 0;
      else if (++idle >= watchdog_us) break;
      last = rsb().xfers;
    end
    `uvm_error("WATCHDOG", $sformatf({"no bus transfer ended for %0d us after an error: the program ",
                                      "is stuck with %0d word(s) expected"},
                                     watchdog_us, env.sb.outstanding()))
    phase.drop_objection(this);           // the one super.run_phase raised
  endtask

  function hostlink_regs_env renv();
    hostlink_regs_env e;
    void'($cast(e, env));
    return e;
  endfunction

  function hostlink_regs_scoreboard rsb();
    hostlink_regs_scoreboard s;
    void'($cast(s, env.sb));
    return s;
  endfunction

  function hostlink_regs_coverage rcov();
    hostlink_regs_coverage c;
    void'($cast(c, env.cov));
    return c;
  endfunction

  // The test's virtual sequence, with this level's knobs.
  virtual function hostlink_regs_vseq_base make_regs_vseq();
    `uvm_fatal("NOSEQ", "this test does not say what to run")
    return null;
  endfunction

  function hostlink_vseq_base make_vseq();
    hostlink_regs_vseq_base vs = make_regs_vseq();
    vs.unread_max = rcfg.unread;
    return vs;
  endfunction
endclass
