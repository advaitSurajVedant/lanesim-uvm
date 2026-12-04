// Agent: driver, monitor, sequencer for one tile
class tile_agent_cfg extends uvm_object;
  `uvm_object_utils(tile_agent_cfg)
  virtual lanesim_if vif;
  string             tile = "dut";
  function new(string name = "tile_agent_cfg");
    super.new(name);
  endfunction
endclass
