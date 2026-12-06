// Environment: the host agent, the scoreboard and its model, coverage, and (unless real tiles are
// on the tile side) the tile agent with its responder.
class rows_env extends uvm_env;
  `uvm_component_utils(rows_env)
  cluster_agent      agent;
  cluster_tile_agent tiles;
  rows_scoreboard sb;
  rows_coverage   cov;
  rows_vsqr       vsqr;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    cluster_agent_cfg cfg;
    if (!uvm_config_db #(cluster_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cluster_agent_cfg not set")
    agent = cluster_agent::type_id::create("agent", this);
    if (cfg.tile_responder) tiles = cluster_tile_agent::type_id::create("tiles", this);
    sb    = rows_scoreboard::type_id::create("sb", this);
    cov   = rows_coverage::type_id::create("cov", this);
    vsqr  = rows_vsqr::type_id::create("vsqr", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    agent.mon.ap.connect(sb.fifo.analysis_export);
    if (tiles != null) begin
      tiles.mon.ap.connect(sb.tile_fifo.analysis_export);
      sb.tile_side = 1'b1;
    end
    sb.info_ap.connect(cov.analysis_export);
    vsqr.sqr = agent.sqr;
    vsqr.sb  = sb;
  endfunction
endclass
