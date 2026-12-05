// The environment: the command and result agents on the host clock, the cluster agent on the
// cluster clock, the scoreboard and the coverage.
class hostlink_env extends uvm_env;
  `uvm_component_utils(hostlink_env)
  hostlink_cmd_agent     cmd;
  hostlink_rsp_agent     rsp;
  hostlink_cluster_agent cluster;
  hostlink_scoreboard    sb;
  hostlink_coverage      cov;
  hostlink_vsqr          vsqr;
  hostlink_cfg           cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "hostlink_cfg not set")
    cmd     = hostlink_cmd_agent::type_id::create("cmd", this);
    rsp     = hostlink_rsp_agent::type_id::create("rsp", this);
    cluster = hostlink_cluster_agent::type_id::create("cluster", this);
    sb      = hostlink_scoreboard::type_id::create("sb", this);
    cov     = hostlink_coverage::type_id::create("cov", this);
    vsqr    = hostlink_vsqr::type_id::create("vsqr", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    cmd.mon.ap.connect(sb.imp);
    rsp.mon.ap.connect(sb.imp);
    cluster.mon.ap.connect(sb.imp);
    cmd.mon.ap.connect(cov.analysis_export);
    rsp.mon.ap.connect(cov.analysis_export);
    cluster.mon.ap.connect(cov.analysis_export);
    sb.model     = cluster.model;
    vsqr.cmd_sqr = cmd.sqr;
    vsqr.cfg     = cfg;
    vsqr.sb      = sb;
  endfunction
endclass
