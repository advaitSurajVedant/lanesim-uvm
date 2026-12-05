// The register front-end level's environment: the link level's environment with its command and
// result agents passive (their monitors watch the cmd and rsp wires between hostlink_regs and
// hostlink), plus the bus agent that plays the CPU. The factory swaps in the subclasses of this
// level for the scoreboard, the coverage and the virtual sequencer.
class hostlink_regs_env extends hostlink_env;
  `uvm_component_utils(hostlink_regs_env)
  hostlink_bus_agent bus;
  hostlink_regs_cfg  rcfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    set_inst_override_by_type("vsqr", hostlink_vsqr::get_type(), hostlink_regs_vsqr::get_type());
    set_inst_override_by_type("sb", hostlink_scoreboard::get_type(), hostlink_regs_scoreboard::get_type());
    set_inst_override_by_type("cov", hostlink_coverage::get_type(), hostlink_regs_coverage::get_type());
    super.build_phase(phase);
    if (!$cast(rcfg, cfg)) `uvm_fatal("NOCFG", "hostlink_regs_cfg not set")
    cmd.is_active = UVM_PASSIVE;
    rsp.is_active = UVM_PASSIVE;
    bus = hostlink_bus_agent::type_id::create("bus", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    hostlink_regs_vsqr       rv;
    hostlink_regs_scoreboard rsb;
    hostlink_regs_coverage   rcov;
    super.connect_phase(phase);
    if (!$cast(rv, vsqr) || !$cast(rsb, sb) || !$cast(rcov, cov))
      `uvm_fatal("FACTORY", "the overrides of the register front-end level did not apply")
    rv.bus_sqr = bus.sqr;
    rv.rcfg    = rcfg;
    cmd.mon.ap.connect(rsb.wire_imp);
    rsp.mon.ap.connect(rsb.wire_imp);
    bus.mon.ap.connect(rsb.bus_imp);
    bus.mon.ap.connect(rcov.bus_imp);
  endfunction
endclass
