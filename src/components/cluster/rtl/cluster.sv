// cluster: the control and the exchange that let TILES tiles run one design together. The tiles
// are outside the cluster: it drives their ports from its tile side, starts them together, waits
// for all of them and then copies rows between them.
//
// src/components/cluster/README.md is the specification: the ports, the load kinds, the exchange table, the
// errors and the timing. This file only connects the modules; each module's header says what it
// does.
//
//   module            does
//   ----------------  ---------------------------------------------------------------------------
//   cluster_ctrl      start, the wait for every tile, busy, done, error, cycles; the load decode
//                     and each tile's first flip-flop row
//   cluster_exchange  the exchange table and the copy pipeline; the row port of every tile, for
//                     the host while idle and for the exchange while busy
//
// The tile side has one port for each tile port the cluster drives or reads, named tile_<port>
// (src/components/tile/README.md has the tile's ports):
//
//   port              dir  per tile  from / to
//   ----------------  ---  --------  ----------------------------------------------------------
//   tile_start        out  shared    cluster_ctrl: every tile starts on the same clock
//   tile_prog_we      out  yes       cluster_ctrl: a LOAD_PROG word for this tile
//   tile_prog_addr    out  shared    load_addr, all AW bits (10 at AW = 10)
//   tile_prog_wdata   out  shared    load_wdata[IW-1:0] (74:0 at AW = 10), one instruction
//   tile_cfg_ff_base  out  yes       cluster_ctrl: the tile's first flip-flop row
//   tile_row_we       out  yes       cluster_exchange: the host's row access while idle, the
//   tile_row_re       out  yes       exchange's copy while busy
//   tile_row_addr     out  yes
//   tile_row_wdata    out  shared
//   tile_row_rdata    in   yes       cluster_exchange: taken ROW_RD_LAT clocks after tile_row_re
//   tile_done         in   yes       cluster_ctrl: the tile's run has ended
//   tile_error        in   yes       cluster_ctrl: into the sticky error
//
// The cluster does not use a tile's busy, row_rvalid or cycles.
//
// A run keeps the cluster busy for L + 9 + X + S + RUN_C clocks: L the longest program, X the
// exchange entries, S the stalls (cluster_pkg).
//
// Signals between modules carry the name of the block that drives them (ctrl_, xchg_).
// cluster_sva is bound to this module and reads them, and the ports, by those names.
module cluster
  import tile_pkg::*;
  import cluster_pkg::*;
#(
  parameter int                TILES      = 2,           // 1 to MAX_TILES (16), checked
  parameter int                XCHG_DEPTH = DEFAULT_XCHG_DEPTH,  // entries in the exchange table, 2 to 2**LAW, checked
  parameter int                LANES      = DEFAULT_LANES,
  parameter logic [N_BUGS-1:0] BUGS       = '0           // planted bugs, for testbenches only
) (
  input  logic              clk,
  input  logic              rst_n,

  // host side: load port, everything the compiler produces
  input  logic              load_we,
  input  load_sel_e         load_sel,
  input  tile_t             load_tile,
  input  logic [LAW-1:0]    load_addr,
  input  logic [LW-1:0]     load_wdata,

  // host side: row port, one row of one tile
  input  logic              row_we,
  input  logic              row_re,
  input  tile_t             row_tile,
  input  row_t              row_addr,
  input  logic [LANES-1:0]  row_wdata,
  output logic [LANES-1:0]  row_rdata,
  output logic              row_rvalid,

  // host side: run control and status
  input  logic              start,
  output logic              busy,
  output logic              done,
  output logic              error,
  output logic [31:0]       cycles,

  // tile side: to the tiles
  output logic              tile_start,
  output logic              tile_prog_we     [TILES],
  output logic [LAW-1:0]    tile_prog_addr,
  output instr_t            tile_prog_wdata,
  output logic [AW-1:0]     tile_cfg_ff_base [TILES],
  output logic              tile_row_we      [TILES],
  output logic              tile_row_re      [TILES],
  output row_t              tile_row_addr    [TILES],
  output logic [LANES-1:0]  tile_row_wdata,

  // tile side: from the tiles
  input  logic [LANES-1:0]  tile_row_rdata   [TILES],
  input  logic              tile_done        [TILES],
  input  logic              tile_error       [TILES]
);

  // Build-time checks: a tile number has TW bits, so more than 2**TW tiles would alias.
  if (TILES < 1 || TILES > MAX_TILES) begin : g_bad_tiles
    $fatal(1, "cluster: TILES = %0d; it must be 1 to %0d (2**TW, TW = %0d tile number bits)",
           TILES, MAX_TILES, TW);
  end

  // The table is loaded at a LAW-bit load address, and its RAM needs an address of 1 bit or more.
  if (XCHG_DEPTH < 2 || XCHG_DEPTH > 2 ** LAW) begin : g_bad_xchg_depth
    $fatal(1, "cluster: XCHG_DEPTH = %0d; it must be 2 to %0d (2**LAW, LAW = %0d load address bits)",
           XCHG_DEPTH, 2 ** LAW, LAW);
  end

  // The copy entry's load word holds each row field and tile at a fixed position of XL_ROW_W
  // and XL_TILE_W bits, the source and the destination in two halves of XL_HALF bits.
  if (RW > XL_ROW_W || TW > XL_TILE_W || LW < XL_W) begin : g_bad_xchg_word
    $fatal(1, "cluster: RW = %0d, TW = %0d, LW = %0d; the copy entry's load word needs RW <= %0d, TW <= %0d, LW >= %0d",
           RW, TW, LW, XL_ROW_W, XL_TILE_W, XL_W);
  end

  // cluster_ctrl
  logic ctrl_xchg_we, ctrl_len_we, ctrl_xchg_run;

  // cluster_exchange
  logic xchg_fin, xchg_skip, xchg_stall, xchg_rd;

  // A program word goes to every tile; tile_prog_we says which one takes it.
  assign tile_prog_addr  = load_addr;
  assign tile_prog_wdata = instr_t'(load_wdata[IW-1:0]);

  cluster_ctrl #(.TILES(TILES), .XCHG_DEPTH(XCHG_DEPTH), .BUGS(BUGS)) u_ctrl (
    .clk            (clk),
    .rst_n          (rst_n),
    .load_we        (load_we),
    .load_sel       (load_sel),
    .load_tile      (load_tile),
    .load_len       (load_wdata[XLW-1:0]),
    .load_ff_base   (load_wdata[AW-1:0]),
    .row_we         (row_we),
    .row_re         (row_re),
    .row_tile       (row_tile),
    .start          (start),
    .busy           (busy),
    .done           (done),
    .error          (error),
    .cycles         (cycles),
    .ctrl_tile_start(tile_start),
    .ctrl_prog_we   (tile_prog_we),
    .ctrl_ff_base   (tile_cfg_ff_base),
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
    .load_entry    (xchg_entry(load_wdata)),
    .load_len      (load_wdata[XLW-1:0]),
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
    .xc_row_we     (tile_row_we),
    .xc_row_re     (tile_row_re),
    .xc_row_addr   (tile_row_addr),
    .xc_row_wdata  (tile_row_wdata),
    .tile_row_rdata(tile_row_rdata)
  );

endmodule
