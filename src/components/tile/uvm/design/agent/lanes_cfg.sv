// Configuration
class lanes_cfg extends uvm_object;
  `uvm_object_utils(lanes_cfg)
  virtual tile_if   tile_vif;
  virtual ref_lanes_if ref_vif;
  string               prog_file = "build/acc/prog.hex";
  int unsigned         min_dist  = DEFAULT_MIN_DIST;   // the MIN_DIST the tile is built with

  function new(string name = "lanes_cfg");
    super.new(name);
  endfunction
endclass
