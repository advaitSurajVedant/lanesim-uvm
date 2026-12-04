// cluster: TILES tiles that run one design together, and the exchange that copies rows between
// them after every run.
//
// cluster/README.md is the specification: the ports, the load kinds, the exchange table, the
// errors and the timing. This file only connects the modules; each module's header says what it
// does.
//
//   module            does
//   ----------------  ---------------------------------------------------------------------------
//   cluster_ctrl      start, the wait for every tile, busy, done, error, cycles; the load decode
//                     and each tile's first flip-flop row
//   cluster_exchange  the exchange table and the copy pipeline; the row port of every tile, for
//                     the host while idle and for the exchange while busy
//   tile              TILES copies of the tile (tile/README.md), unchanged
//
// A run keeps the cluster busy for L + 9 + X + S + RUN_C clocks: L the longest program, X the
// exchange entries, S the stalls (cluster_pkg).
//
// Signals between modules carry the name of the block that drives them (ctrl_, xchg_, xc_,
// tile_). cluster_sva is bound to this module and reads them by those names.
module cluster
  import tile_pkg::*;
  import cluster_pkg::*;
#(
  parameter int                TILES      = 2,           // 1 to 16
  parameter int                XCHG_DEPTH = 1024,        // entries in the exchange table
  parameter int                LANES      = DEFAULT_LANES,
  parameter int                PROG_DEPTH = 1024,
  parameter logic [N_BUGS-1:0] BUGS       = '0           // planted bugs, for testbenches only
) (
  input  logic              clk,
  input  logic              rst_n,

  // load port: everything the compiler produces
  input  logic              load_we,
  input  load_sel_e         load_sel,
  input  tile_t             load_tile,
  input  logic [AW-1:0]     load_addr,
  input  logic [LW-1:0]     load_wdata,

  // row port: one row of one tile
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

  // cluster_ctrl
  logic             ctrl_tile_start;
  logic             ctrl_prog_we [TILES];
  logic [AW-1:0]    ctrl_ff_base [TILES];
  logic             ctrl_xchg_we, ctrl_len_we, ctrl_xchg_run;

  // cluster_exchange
  logic             xchg_fin, xchg_skip, xchg_stall, xchg_rd;
  logic             xc_row_we   [TILES];
  logic             xc_row_re   [TILES];
  row_t             xc_row_addr [TILES];
  logic [LANES-1:0] xc_row_wdata;

  // the tiles
  logic             tile_busy       [TILES];
  logic             tile_done       [TILES];
  logic             tile_error      [TILES];
  logic [31:0]      tile_cycles     [TILES];
  logic [LANES-1:0] tile_row_rdata  [TILES];
  logic             tile_row_rvalid [TILES];

  cluster_ctrl #(.TILES(TILES), .XCHG_DEPTH(XCHG_DEPTH), .BUGS(BUGS)) u_ctrl (
    .clk            (clk),
    .rst_n          (rst_n),
    .load_we        (load_we),
    .load_sel       (load_sel),
    .load_tile      (load_tile),
    .load_len       (load_wdata[10:0]),
    .load_ff_base   (load_wdata[AW-1:0]),
    .row_we         (row_we),
    .row_re         (row_re),
    .row_tile       (row_tile),
    .start          (start),
    .busy           (busy),
    .done           (done),
    .error          (error),
    .cycles         (cycles),
    .ctrl_tile_start(ctrl_tile_start),
    .ctrl_prog_we   (ctrl_prog_we),
    .ctrl_ff_base   (ctrl_ff_base),
    .tile_done      (tile_done),
    .tile_error     (tile_error),
    .ctrl_xchg_we   (ctrl_xchg_we),
    .ctrl_len_we    (ctrl_len_we),
    .ctrl_xchg_run  (ctrl_xchg_run),
    .xchg_fin       (xchg_fin),
    .xchg_skip      (xchg_skip)
  );

  cluster_exchange #(.TILES(TILES), .XCHG_DEPTH(XCHG_DEPTH), .LANES(LANES), .BUGS(BUGS)) u_xchg (
    .clk           (clk),
    .rst_n         (rst_n),
    .ctrl_xchg_we  (ctrl_xchg_we),
    .ctrl_len_we   (ctrl_len_we),
    .load_addr     (load_addr),
    .load_entry    (load_wdata[XW-1:0]),
    .load_len      (load_wdata[10:0]),
    .busy          (busy),
    .ctrl_xchg_run (ctrl_xchg_run),
    .xchg_fin      (xchg_fin),
    .xchg_skip     (xchg_skip),
    .xchg_stall    (xchg_stall),
    .xchg_rd       (xchg_rd),
    .row_we        (row_we),
    .row_re        (row_re),
    .row_tile      (row_tile),
    .row_addr      (row_addr),
    .row_wdata     (row_wdata),
    .row_rdata     (row_rdata),
    .row_rvalid    (row_rvalid),
    .xc_row_we     (xc_row_we),
    .xc_row_re     (xc_row_re),
    .xc_row_addr   (xc_row_addr),
    .xc_row_wdata  (xc_row_wdata),
    .tile_row_rdata(tile_row_rdata)
  );

  for (genvar k = 0; k < TILES; k++) begin : g_tile
    tile #(.LANES(LANES), .PROG_DEPTH(PROG_DEPTH)) u_tile (
      .clk        (clk),
      .rst_n      (rst_n),
      .cfg_ff_base(ctrl_ff_base[k]),
      .prog_we    (ctrl_prog_we[k]),
      .prog_addr  ($clog2(PROG_DEPTH)'(load_addr)),
      .prog_wdata (instr_t'(load_wdata[IW-1:0])),
      .row_we     (xc_row_we[k]),
      .row_re     (xc_row_re[k]),
      .row_addr   (xc_row_addr[k]),
      .row_wdata  (xc_row_wdata),
      .row_rdata  (tile_row_rdata[k]),
      .row_rvalid (tile_row_rvalid[k]),
      .start      (ctrl_tile_start),
      .busy       (tile_busy[k]),
      .done       (tile_done[k]),
      .error      (tile_error[k]),
      .cycles     (tile_cycles[k])
    );
  end

endmodule
