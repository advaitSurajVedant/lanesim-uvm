// system_cluster: TILES tiles and the cluster wired together. The host drives the cluster's host
// side; the cluster drives every tile and collects their rows and status.
//
// src/rtl/README.md is the specification. This file only connects the blocks; each component's README
// says what its block does.
//
//   block              module   does
//   -----------------  -------  --------------------------------------------------------------
//   u_cluster          cluster  start, wait, exchange, status; the load decode (src/components/cluster/README.md)
//   g_tile[k].u_tile   tile     runs tile k's program on LANES lanes (src/components/tile/README.md)
//
// The ports are the cluster's host side. The signals between the cluster and the tiles carry the
// cluster's tile-side port names (tile_<port>). A tile's busy, row_rvalid and cycles go nowhere;
// system_cluster_sva reads busy and row_rvalid. Three signals pass through a planted bug (BUGS,
// system_pkg); with BUGS = 0 each is a plain wire:
//   clu_tile_row_rdata  tile_row_rdata as the cluster gets it
//   tiles_cfg_ff_base   tile_cfg_ff_base as the tiles get it
//   clu_tile_error      tile_error as the cluster gets it
module system_cluster
  import tile_pkg::*;
  import cluster_pkg::*;
#(
  parameter int                            TILES      = 2,              // 1 to MAX_TILES (16), checked
  parameter int                            XCHG_DEPTH = DEFAULT_XCHG_DEPTH,  // entries in the exchange table
  parameter int                            LANES      = DEFAULT_LANES,
  parameter int                            PROG_DEPTH = DEFAULT_PROG_DEPTH,  // instructions per tile, 2 to 2**LAW, checked
  parameter logic [system_pkg::N_BUGS-1:0] BUGS       = '0              // planted bugs; 0 = none
) (
  input  logic              clk,
  input  logic              rst_n,

  // load port
  input  logic              load_we,
  input  load_sel_e         load_sel,
  input  tile_t             load_tile,
  input  logic [LAW-1:0]    load_addr,
  input  logic [LW-1:0]     load_wdata,

  // row port
  input  logic              row_we,
  input  logic              row_re,
  input  tile_t             row_tile,
  input  row_t              row_addr,
  input  logic [LANES-1:0]  row_wdata,
  output logic [LANES-1:0]  row_rdata,
  output logic              row_rvalid,

  // run control and status
  input  logic              start,
  output logic              busy,
  output logic              done,
  output logic              error,
  output logic [31:0]       cycles
);

  // Build-time checks: a tile number has TW bits, so more than 2**TW tiles would alias.
  if (TILES < 1 || TILES > MAX_TILES) begin : g_bad_tiles
    $fatal(1, "system_cluster: TILES = %0d; it must be 1 to %0d (2**TW, TW = %0d tile number bits)",
           TILES, MAX_TILES, TW);
  end

  // A program is loaded at a LAW-bit load address, and the tile's program RAM needs an address of
  // 1 bit or more.
  if (PROG_DEPTH < 2 || PROG_DEPTH > 2 ** LAW) begin : g_bad_prog_depth
    $fatal(1, "system_cluster: PROG_DEPTH = %0d; it must be 2 to %0d (2**LAW, LAW = %0d load address bits)",
           PROG_DEPTH, 2 ** LAW, LAW);
  end

  // cluster to the tiles
  logic             tile_start;
  logic             tile_prog_we     [TILES];
  logic [LAW-1:0]   tile_prog_addr;
  instr_t           tile_prog_wdata;
  logic [AW-1:0]    tile_cfg_ff_base [TILES];
  logic             tile_row_we      [TILES];
  logic             tile_row_re      [TILES];
  row_t             tile_row_addr    [TILES];
  logic [LANES-1:0] tile_row_wdata;

  // the tiles to the cluster
  logic [LANES-1:0] tile_row_rdata   [TILES];
  logic             tile_done        [TILES];
  logic             tile_error       [TILES];

  // the tiles, not used by the cluster
  logic             tile_busy        [TILES];
  logic             tile_row_rvalid  [TILES];
  logic [31:0]      tile_cycles      [TILES];

  // the three wires a planted bug can change
  logic [LANES-1:0] clu_tile_row_rdata [TILES];
  logic [AW-1:0]    tiles_cfg_ff_base  [TILES];
  logic             clu_tile_error     [TILES];

  for (genvar k = 0; k < TILES; k++) begin : g_wire
    // BUG_RDATA_SWAP: tiles 0 and 1 trade their row read data (with 2 tiles or more)
    if (k < 2 && TILES >= 2) begin : g_swap
      assign clu_tile_row_rdata[k] = BUGS[system_pkg::BUG_RDATA_SWAP] ? tile_row_rdata[1 - k]
                                                                      : tile_row_rdata[k];
    end else begin : g_plain
      assign clu_tile_row_rdata[k] = tile_row_rdata[k];
    end
    // BUG_FF_BASE_0: every tile gets tile 0's first flip-flop row
    assign tiles_cfg_ff_base[k] = BUGS[system_pkg::BUG_FF_BASE_0] ? tile_cfg_ff_base[0]
                                                                  : tile_cfg_ff_base[k];
    // BUG_ERROR_LOW: the cluster never sees tile 0's error
    assign clu_tile_error[k] = BUGS[system_pkg::BUG_ERROR_LOW] && k == 0 ? 1'b0 : tile_error[k];
  end

  cluster #(.TILES(TILES), .XCHG_DEPTH(XCHG_DEPTH), .LANES(LANES)) u_cluster (
    .clk, .rst_n,
    .load_we, .load_sel, .load_tile, .load_addr, .load_wdata,
    .row_we, .row_re, .row_tile, .row_addr, .row_wdata, .row_rdata, .row_rvalid,
    .start, .busy, .done, .error, .cycles,
    .tile_start, .tile_prog_we, .tile_prog_addr, .tile_prog_wdata, .tile_cfg_ff_base,
    .tile_row_we, .tile_row_re, .tile_row_addr, .tile_row_wdata,
    .tile_row_rdata(clu_tile_row_rdata), .tile_done, .tile_error(clu_tile_error)
  );

  for (genvar k = 0; k < TILES; k++) begin : g_tile
    tile #(.LANES(LANES), .PROG_DEPTH(PROG_DEPTH)) u_tile (
      .clk        (clk),
      .rst_n      (rst_n),
      .cfg_ff_base(tiles_cfg_ff_base[k]),
      .prog_we    (tile_prog_we[k]),
      .prog_addr  ($clog2(PROG_DEPTH)'(tile_prog_addr)),
      .prog_wdata (tile_prog_wdata),
      .row_we     (tile_row_we[k]),
      .row_re     (tile_row_re[k]),
      .row_addr   (tile_row_addr[k]),
      .row_wdata  (tile_row_wdata),
      .row_rdata  (tile_row_rdata[k]),
      .row_rvalid (tile_row_rvalid[k]),
      .start      (tile_start),
      .busy       (tile_busy[k]),
      .done       (tile_done[k]),
      .error      (tile_error[k]),
      .cycles     (tile_cycles[k])
    );
  end

endmodule
