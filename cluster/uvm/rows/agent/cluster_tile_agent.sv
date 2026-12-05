// Tile agent: the tile responder, which plays every tile on the cluster's tile side. Built by
// rows_env only when cluster_agent_cfg.tile_responder is 1 (the cluster's own testbench); with
// real tiles (the top level) it is left out.
class cluster_tile_agent extends uvm_agent;
  `uvm_component_utils(cluster_tile_agent)
  cluster_tile_responder responder;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    responder = cluster_tile_responder::type_id::create("responder", this);
  endfunction
endclass
