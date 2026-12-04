class isa_env extends uvm_env;
  `uvm_component_utils(isa_env)
  tile_agent     ag_v0, ag_v1;
  isa_scoreboard sb;
  isa_coverage   cov;
  isa_vsqr       vsqr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    ag_v0 = tile_agent::type_id::create("ag_v0", this);
    ag_v1 = tile_agent::type_id::create("ag_v1", this);
    sb    = isa_scoreboard::type_id::create("sb", this);
    cov   = isa_coverage::type_id::create("cov", this);
    vsqr  = isa_vsqr::type_id::create("vsqr", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    ag_v0.mon.ap.connect(sb.fifo_v0.analysis_export);
    ag_v1.mon.ap.connect(sb.fifo_v1.analysis_export);
    ag_v1.mon.ap.connect(cov.analysis_export);
    vsqr.sqr_v0 = ag_v0.sqr;
    vsqr.sqr_v1 = ag_v1.sqr;
    vsqr.sb     = sb;
  endfunction
endclass
