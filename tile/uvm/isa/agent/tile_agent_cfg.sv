// Agent: driver, monitor and sequencer on the tile's host port
class tile_agent_cfg extends uvm_object;
  `uvm_object_utils(tile_agent_cfg)
  virtual tile_if vif;
  function new(string name = "tile_agent_cfg");
    super.new(name);
  endfunction
endclass
