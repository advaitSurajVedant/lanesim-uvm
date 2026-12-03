// Configuration
class lanes_cfg extends uvm_object;
  `uvm_object_utils(lanes_cfg)
  virtual lanesim_if   tile_vif;
  virtual ref_lanes_if ref_vif;
  string               prog_file = "build/acc/prog.hex";

  function new(string name = "lanes_cfg");
    super.new(name);
  endfunction
endclass
