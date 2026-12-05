class isa_env extends uvm_env;
  `uvm_component_utils(isa_env)
  tile_agent     agent;
  isa_scoreboard sb;
  isa_coverage   cov;
  isa_vsqr       vsqr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    agent = tile_agent::type_id::create("agent", this);
    sb    = isa_scoreboard::type_id::create("sb", this);
    cov   = isa_coverage::type_id::create("cov", this);
    vsqr  = isa_vsqr::type_id::create("vsqr", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    agent.mon.ap.connect(sb.fifo.analysis_export);
    agent.mon.ap.connect(cov.analysis_export);
    vsqr.sqr = agent.sqr;
    vsqr.sb  = sb;
  endfunction
endclass
