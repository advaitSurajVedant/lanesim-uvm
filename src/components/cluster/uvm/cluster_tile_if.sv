// cluster_tile_if: the cluster's tile side, as the tile responder sees it.
//
// The cluster drives the tile_* outputs; the responder drives tile_row_rdata, tile_done and
// tile_error on the rising edge of clk, as a tile's registers do. rst_n is the cluster's reset.
// src/components/cluster/README.md defines the ports; src/components/tile/README.md the tile ports they connect to.
interface cluster_tile_if #(parameter int TILES = 2) (input logic clk);
  import tile_pkg::*;

  localparam int LANES = DEFAULT_LANES;

  logic             rst_n;
  // from the cluster
  logic             tile_start;
  logic             tile_prog_we     [TILES];
  logic [AW-1:0]    tile_prog_addr;
  instr_t           tile_prog_wdata;
  logic [AW-1:0]    tile_cfg_ff_base [TILES];
  logic             tile_row_we      [TILES];
  logic             tile_row_re      [TILES];
  row_t             tile_row_addr    [TILES];
  logic [LANES-1:0] tile_row_wdata;
  // to the cluster
  logic [LANES-1:0] tile_row_rdata   [TILES];
  logic             tile_done        [TILES];
  logic             tile_error       [TILES];
endinterface
