// One event of the tile-error monitor: tile `tile` raised its error (in_run: while the cluster was
// busy), or rst_n fell (rst_edge).
class system_tile_obs extends uvm_object;
  `uvm_object_utils(system_tile_obs)
  bit          rst_edge;
  int unsigned tile;
  bit          in_run;

  function new(string name = "system_tile_obs");
    super.new(name);
  endfunction
endclass
