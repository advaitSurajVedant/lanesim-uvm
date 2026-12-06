// The environment: the bus agent (responder and pin monitor), the stream agent (driver and
// monitor), the core monitor, the scoreboard with its memory-map model, and the coverage.
class cpu_env extends uvm_env;
  `uvm_component_utils(cpu_env)
  cpu_bus_agent    bus;
  cpu_stream_agent strm;
  cpu_core_monitor core;
  cpu_scoreboard   sb;
  cpu_coverage     cov;
  cpu_vsqr         vsqr;
  cpu_cfg          cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(cpu_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cpu_cfg not set")
    bus  = cpu_bus_agent::type_id::create("bus", this);
    strm = cpu_stream_agent::type_id::create("strm", this);
    core = cpu_core_monitor::type_id::create("core", this);
    sb   = cpu_scoreboard::type_id::create("sb", this);
    cov  = cpu_coverage::type_id::create("cov", this);
    vsqr = cpu_vsqr::type_id::create("vsqr", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    bus.mon.ap.connect(sb.imp);
    strm.mon.ap.connect(sb.imp);
    core.ap.connect(sb.imp);
    sb.resp   = bus.resp;
    sb.cov    = cov;
    vsqr.cfg  = cfg;
    vsqr.resp = bus.resp;
    vsqr.strm = strm.drv;
    vsqr.sb   = sb;
  endfunction
endclass
