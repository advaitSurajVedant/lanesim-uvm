// system: the hostlink and system_cluster (the cluster and its tiles) wired together. A host on
// its own clock queues commands and collects results; the tiles run the compiled design.
//
// src/rtl/README.md is the specification. This file only connects the blocks; each module's
// header, and the README of its component, says what it does.
//
//   block        module          clock          does
//   -----------  --------------  -------------  -----------------------------------------------
//   u_link       hostlink        host, cluster  commands in, results out; drives the cluster's
//                                               load port, row port and start
//   u_clu_rst    hostlink_reset  cluster        rst_n, released in step with cluster_clk, for
//                                               the cluster
//   u_cluster    system_cluster  cluster        TILES tiles and the cluster
//
// The signals between u_link and u_cluster carry the cluster's port names. Three of them pass
// through a planted bug (BUGS, system_pkg); with BUGS = 0 each is a plain wire. BUGS goes down to
// system_cluster too, which has the bugs between the cluster and the tiles:
//   clu_row_tile  row_tile as the cluster gets it
//   clu_load_sel  load_sel as the cluster gets it
//   link_done     done as the hostlink gets it
module system
  import hostlink_pkg::cmd_t;
  import hostlink_pkg::RSP_W;
  import hostlink_pkg::ROW_W;
  import hostlink_pkg::TILE_W;
  import hostlink_pkg::ROWF_W;
  import hostlink_pkg::KIND_W;
  import hostlink_pkg::LADDR_W;
  import hostlink_pkg::DATA_W;
#(
  parameter int                            TILES      = 2,      // tiles in the cluster, 1 to 16, checked
  parameter int                            PROG_DEPTH = tile_pkg::DEFAULT_PROG_DEPTH,  // instructions per tile
  parameter int                            XCHG_DEPTH = cluster_pkg::DEFAULT_XCHG_DEPTH,  // entries in the exchange table
  parameter int                            DEPTH      = 16,     // words in each hostlink FIFO
  parameter logic [system_pkg::N_BUGS-1:0] BUGS       = '0      // planted bugs; 0 = none
) (
  input  logic             host_clk,
  input  logic             cluster_clk,
  input  logic             rst_n,         // one reset for the hostlink and the cluster

  // host side (host_clk)
  input  logic             cmd_valid,
  output logic             cmd_ready,
  input  cmd_t             cmd,
  output logic             rsp_valid,
  input  logic             rsp_ready,
  output logic [RSP_W-1:0] rsp
);

  // Build-time check: a tile number has cluster_pkg::TW bits, so more tiles would alias.
  if (TILES < 1 || TILES > cluster_pkg::MAX_TILES) begin : g_bad_tiles
    $fatal(1, "system: TILES = %0d; it must be 1 to %0d (2**TW, TW = %0d tile number bits)",
           TILES, cluster_pkg::MAX_TILES, cluster_pkg::TW);
  end

  // Build-time checks: the hostlink computes its widths in its own package; they must be the
  // cluster's and the tile's. The row width needs no check: LANES of system_cluster is ROW_W.
  if (TILE_W != cluster_pkg::TW) begin : g_bad_tile_w
    $fatal(1, "system: hostlink_pkg::TILE_W = %0d, cluster_pkg::TW = %0d; they must be equal",
           TILE_W, cluster_pkg::TW);
  end
  if (ROWF_W != tile_pkg::RW) begin : g_bad_rowf_w
    $fatal(1, "system: hostlink_pkg::ROWF_W = %0d, tile_pkg::RW = %0d; they must be equal",
           ROWF_W, tile_pkg::RW);
  end
  if (LADDR_W != cluster_pkg::LAW) begin : g_bad_laddr_w
    $fatal(1, "system: hostlink_pkg::LADDR_W = %0d, cluster_pkg::LAW = %0d; they must be equal",
           LADDR_W, cluster_pkg::LAW);
  end
  if (DATA_W != cluster_pkg::LW) begin : g_bad_data_w
    $fatal(1, "system: hostlink_pkg::DATA_W = %0d, cluster_pkg::LW = %0d; they must be equal",
           DATA_W, cluster_pkg::LW);
  end
  if (KIND_W != $bits(cluster_pkg::load_sel_e)) begin : g_bad_kind_w
    $fatal(1, "system: hostlink_pkg::KIND_W = %0d, $bits(cluster_pkg::load_sel_e) = %0d; they must be equal",
           KIND_W, $bits(cluster_pkg::load_sel_e));
  end

  // hostlink_reset for the cluster
  logic                     clu_rst_n;

  // hostlink to cluster: load port, row port, start
  logic                     load_we;
  logic [KIND_W-1:0]        load_sel;
  logic [TILE_W-1:0]        load_tile;
  logic [LADDR_W-1:0]       load_addr;
  logic [DATA_W-1:0]        load_wdata;
  logic                     row_we;
  logic                     row_re;
  logic [TILE_W-1:0]        row_tile;
  logic [ROWF_W-1:0]        row_addr;
  logic [ROW_W-1:0]         row_wdata;
  logic                     start;

  // cluster to hostlink: rows and status
  logic [ROW_W-1:0]         row_rdata;
  logic                     row_rvalid;
  logic                     busy;
  logic                     done;
  logic                     error;
  logic [31:0]              cycles;

  // the three wires a planted bug can change
  cluster_pkg::tile_t       clu_row_tile;
  cluster_pkg::load_sel_e   clu_load_sel;
  logic                     link_done;

  assign clu_row_tile = BUGS[system_pkg::BUG_TILE_SWAP] ? {row_tile[TILE_W-1:2], row_tile[0], row_tile[1]}
                                                        : row_tile;
  assign clu_load_sel = cluster_pkg::load_sel_e'(BUGS[system_pkg::BUG_SEL_LOW] ? {1'b0, load_sel[0]}
                                                                               : load_sel);
  assign link_done    = BUGS[system_pkg::BUG_DONE_BUSY] ? busy : done;

  hostlink #(.DEPTH(DEPTH), .ROW_LAT(cluster_pkg::HOST_RD_LAT)) u_link (
    .host_clk, .cluster_clk, .rst_n,
    .cmd_valid, .cmd_ready, .cmd, .rsp_valid, .rsp_ready, .rsp,
    .load_we, .load_sel, .load_tile, .load_addr, .load_wdata,
    .row_we, .row_re, .row_tile, .row_addr, .row_wdata, .row_rdata, .row_rvalid,
    .start, .busy, .done(link_done), .error, .cycles
  );

  hostlink_reset u_clu_rst (.clk(cluster_clk), .rst_n, .rst_n_sync(clu_rst_n));

  system_cluster #(.TILES(TILES), .XCHG_DEPTH(XCHG_DEPTH), .LANES(ROW_W), .PROG_DEPTH(PROG_DEPTH),
                   .BUGS(BUGS)) u_cluster (
    .clk(cluster_clk), .rst_n(clu_rst_n),
    .load_we, .load_sel(clu_load_sel), .load_tile, .load_addr, .load_wdata,
    .row_we, .row_re, .row_tile(clu_row_tile), .row_addr, .row_wdata, .row_rdata, .row_rvalid,
    .start, .busy, .done, .error, .cycles
  );

endmodule
