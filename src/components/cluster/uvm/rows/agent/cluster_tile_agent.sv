// Tile agent: the tile responder, which plays every tile on the cluster's tile side, and the tile
// monitor, which reports the load words that reach the tiles. Built by
// rows_env only when cluster_agent_cfg.tile_responder is 1 (the cluster's own testbench); with
// real tiles (the top level) it is left out.
class cluster_tile_agent extends uvm_agent;
  `uvm_component_utils(cluster_tile_agent)
  cluster_tile_responder responder;
  cluster_tile_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    responder = cluster_tile_responder::type_id::create("responder", this);
    mon       = cluster_tile_monitor::type_id::create("mon", this);
  endfunction
endclass
