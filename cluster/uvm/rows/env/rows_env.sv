class rows_env extends uvm_env;
  `uvm_component_utils(rows_env)
  cluster_agent   agent;
  rows_scoreboard sb;
  rows_coverage   cov;
  rows_vsqr       vsqr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    agent = cluster_agent::type_id::create("agent", this);
    sb    = rows_scoreboard::type_id::create("sb", this);
    cov   = rows_coverage::type_id::create("cov", this);
    vsqr  = rows_vsqr::type_id::create("vsqr", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    agent.mon.ap.connect(sb.fifo.analysis_export);
    sb.info_ap.connect(cov.analysis_export);
    vsqr.sqr = agent.sqr;
    vsqr.sb  = sb;
  endfunction
endclass
