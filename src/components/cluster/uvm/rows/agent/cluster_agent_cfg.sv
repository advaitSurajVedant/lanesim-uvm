// The environment's configuration: the host side the agent drives, and the tile side.
class cluster_agent_cfg extends uvm_object;
  `uvm_object_utils(cluster_agent_cfg)
  virtual cluster_if               vif;              // the cluster's host side
  virtual cluster_tile_if #(TILES) tvif;             // the cluster's tile side, for the responder
  bit                              tile_responder = 1'b1;   // 0: real tiles are on the tile side
  // The responder's tile_error clock: clocks after tile_start, 1 to N + 10 (N + 10 is the clock
  // of tile_done). -1: a random clock in that range. Read at each tile_start.
  int                              tile_error_offset = -1;
  function new(string name = "cluster_agent_cfg");
    super.new(name);
  endfunction
endclass
