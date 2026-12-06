// Tile monitor: passive, on the cluster's tile side. Reports every program word a tile takes
// (tile_prog_we: tile, tile_prog_addr, tile_prog_wdata) and every change of a tile's first
// flip-flop row (tile_cfg_ff_base), each with the clock edge, counted from time 0 as
// cluster_monitor counts. Nothing is reported while rst_n is low. The scoreboard compares them
// with the load port. Built with the tile responder (cluster_tile_agent).
class cluster_tile_monitor extends uvm_monitor;
  `uvm_component_utils(cluster_tile_monitor)
  uvm_analysis_port #(cluster_obs) ap;
  cluster_agent_cfg                cfg;
  virtual cluster_tile_if #(TILES) v;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(cluster_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cluster_agent_cfg not set")
    v = cfg.tvif;
    if (v == null) `uvm_fatal("NOCFG", "cluster_agent_cfg.tvif not set: no tile side to watch")
  endfunction

  task run_phase(uvm_phase phase);
    logic [AW-1:0]   prev [TILES];
    longint unsigned edge_n = 0;
    foreach (prev[k]) prev[k] = '0;
    forever begin
      @(posedge v.clk);
      edge_n++;
      for (int k = 0; k < TILES; k++) begin
        if (v.rst_n === 1'b1 && v.tile_prog_we[k] === 1'b1) begin
          cluster_obs o = cluster_obs::type_id::create("obs");
          o.kind = O_TILE_PROG;
          o.at   = edge_n;
          o.tile = tile_t'(k);
          o.addr = v.tile_prog_addr;
          o.word = LW'(v.tile_prog_wdata);
          ap.write(o);
        end
        if (v.rst_n === 1'b1 && v.tile_cfg_ff_base[k] !== prev[k]) begin
          cluster_obs o = cluster_obs::type_id::create("obs");
          o.kind = O_TILE_FF;
          o.at   = edge_n;
          o.tile = tile_t'(k);
          o.addr = v.tile_cfg_ff_base[k];
          ap.write(o);
        end
        prev[k] = v.tile_cfg_ff_base[k];
      end
    end
  endtask
endclass
