// system_cluster_sva: assertions on the boundary between the cluster and its real tiles, bound
// into system_cluster. They read the tile_* wires and the tile outputs the cluster does not use
// (busy, row_rvalid), so they hold only where real tiles are wired to the cluster.
//
//   a_busy_after_start    every tile's busy is high in the clock after tile_start
//   a_busy_has_start      a tile's busy rises only in the clock after tile_start
//   a_read_valid          the cluster samples a tile's row ROW_RD_LAT clocks after tile_row_re;
//                         the tile's row_rvalid is high in that clock
//   a_valid_has_read      a tile's row_rvalid has its tile_row_re ROW_RD_LAT clocks earlier
//   a_quiet_while_busy    no row access and no program write to a tile while its busy is high
//
// The cluster's and the tiles' own assertions (cluster_sva, tile_sva) stay bound here too.
`ifdef LANESIM_UVM
  `define SYSTEM_CLUSTER_SVA_ERR(msg) `uvm_error("SYSTEM_CLUSTER_SVA", msg)
`else
  `define SYSTEM_CLUSTER_SVA_ERR(msg) $error("SYSTEM_CLUSTER_SVA: %s", msg);
`endif

module system_cluster_sva
  import tile_pkg::ROW_RD_LAT;
`ifdef LANESIM_UVM
  import uvm_pkg::*;
`endif
#(
  parameter int TILES = 2
) (
  input logic clk,
  input logic rst_n,
  input logic tile_start,
  input logic tile_prog_we    [TILES],
  input logic tile_row_we     [TILES],
  input logic tile_row_re     [TILES],
  input logic tile_busy       [TILES],
  input logic tile_row_rvalid [TILES]
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  for (genvar k = 0; k < TILES; k++) begin : g_tile
    a_busy_after_start: assert property (tile_start |=> tile_busy[k])
      else `SYSTEM_CLUSTER_SVA_ERR($sformatf("tile %0d was not busy in the clock after tile_start", k))
    a_busy_has_start: assert property ($rose(tile_busy[k]) |-> $past(tile_start))
      else `SYSTEM_CLUSTER_SVA_ERR($sformatf("tile %0d went busy without tile_start", k))
    a_read_valid: assert property (tile_row_re[k] |-> ##ROW_RD_LAT tile_row_rvalid[k])
      else `SYSTEM_CLUSTER_SVA_ERR($sformatf("tile %0d: row_rvalid low %0d clocks after tile_row_re, when the cluster takes the row", k, ROW_RD_LAT))
    a_valid_has_read: assert property (tile_row_rvalid[k] |-> $past(tile_row_re[k], ROW_RD_LAT))
      else `SYSTEM_CLUSTER_SVA_ERR($sformatf("tile %0d: row_rvalid without a tile_row_re %0d clocks earlier", k, ROW_RD_LAT))
    a_quiet_while_busy: assert property (tile_busy[k] |-> !tile_row_we[k] && !tile_row_re[k] && !tile_prog_we[k])
      else `SYSTEM_CLUSTER_SVA_ERR($sformatf("tile %0d was written, read or loaded while its busy was high", k))
  end

endmodule

bind system_cluster system_cluster_sva #(.TILES(TILES)) u_system_cluster_sva (.*);
