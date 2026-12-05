// Base test of the register front-end level: the link level's base test with this level's
// environment (by factory override) and knobs.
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
