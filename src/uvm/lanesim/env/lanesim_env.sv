// The environment: the cpu's stream agent (active) on img_*, the hostlink's command and result
// agents (passive) on the wires between hostlink_regs and the hostlink, the pin monitor, the
// bus monitor (the cpu's loads and stores), the cycle monitor (backdoor), the reference agent on the reference copies, the scoreboard, the
// coverage, the perf counter and the virtual sequencer.
class lanesim_env extends uvm_env;
  `uvm_component_utils(lanesim_env)
  lanesim_cfg           cfg;
  cpu_cfg               ccfg;
  cpu_stream_agent      stream;
  hostlink_cmd_agent    cmd;
  hostlink_rsp_agent    rsp;
  lanesim_pin_monitor   pins;
  lanesim_bus_monitor   bus;
  lanesim_cycle_monitor cyc;
  lanesim_ref_agent     refa;
  lanesim_scoreboard    sb;
  lanesim_coverage      cov;
  lanesim_perf          perf;
  lanesim_vsqr          vsqr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(lanesim_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "lanesim_cfg not set")
    if (!uvm_config_db #(cpu_cfg)::get(this, "", "cfg", ccfg))    `uvm_fatal("NOCFG", "cpu_cfg not set")
    stream = cpu_stream_agent::type_id::create("stream", this);
    cmd    = hostlink_cmd_agent::type_id::create("cmd", this);
    rsp    = hostlink_rsp_agent::type_id::create("rsp", this);
    cmd.is_active = UVM_PASSIVE;
    rsp.is_active = UVM_PASSIVE;
    pins   = lanesim_pin_monitor::type_id::create("pins", this);
    bus    = lanesim_bus_monitor::type_id::create("bus", this);
    cyc    = lanesim_cycle_monitor::type_id::create("cyc", this);
    refa   = lanesim_ref_agent::type_id::create("refa", this);
    sb     = lanesim_scoreboard::type_id::create("sb", this);
    cov    = lanesim_coverage::type_id::create("cov", this);
    perf   = lanesim_perf::type_id::create("perf", this);
    vsqr   = lanesim_vsqr::type_id::create("vsqr", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    pins.ap.connect(sb.end_imp);
    cmd.mon.ap.connect(sb.cmd_imp);
    rsp.mon.ap.connect(sb.rsp_imp);
    cyc.ap.connect(sb.cyc_imp);
    refa.mon.ap.connect(sb.ref_imp);
    stream.ap.connect(sb.stream_imp);
    bus.ap.connect(sb.bus_imp);
    cmd.mon.ap.connect(cov.cmd_imp);
    rsp.mon.ap.connect(cov.rsp_imp);
    stream.ap.connect(cov.stream_imp);
    pins.ap.connect(cov.end_imp);
    cyc.ap.connect(cov.cyc_imp);
    cmd.mon.ap.connect(perf.cmd_imp);
    cyc.ap.connect(perf.cyc_imp);
    vsqr.cfg        = cfg;
    vsqr.ccfg       = ccfg;
    vsqr.stream_sqr = stream.sqr;
    vsqr.ref_sqr    = refa.sqr;
    vsqr.sb         = sb;
  endfunction
endclass
