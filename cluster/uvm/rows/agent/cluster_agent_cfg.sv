// The environment's configuration: the host side the agent drives, and the tile side.
class cluster_agent_cfg extends uvm_object;
  `uvm_object_utils(cluster_agent_cfg)
  virtual cluster_if               vif;              // the cluster's host side
  virtual cluster_tile_if #(TILES) tvif;             // the cluster's tile side, for the responder
  bit                              tile_responder = 1'b1;   // 0: real tiles are on the tile side
  function new(string name = "cluster_agent_cfg");
    super.new(name);
  endfunction
endclass
