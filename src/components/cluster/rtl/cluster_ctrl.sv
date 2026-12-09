// cluster_ctrl: run control, the status the host sees, and the loads into the tiles.
//
// A run has three steps (src/components/cluster/README.md):
//
//   run       `start` starts every tile on the same clock
//   wait      until every tile has pulsed its done; then xchg_run goes high
//   exchange  cluster_exchange copies the table; when its end marker leaves the copy pipeline
//             (xchg_fin), busy falls, done pulses and cycles goes up
//
// It also decodes the load port: a program word goes to one tile's program memory, a first
// flip-flop row into that tile's cfg_ff_base register. Exchange words go to cluster_exchange.
// `error` is set by a tile's error, by a load or a row access that names a tile at or above
// TILES, by a table length above XCHG_DEPTH and by an exchange entry the exchange skips. It
// stays set until reset.
module cluster_ctrl
  import tile_pkg::*;
  import cluster_pkg::*;
#(
  parameter int                TILES      = 2,
  parameter int                XCHG_DEPTH = DEFAULT_XCHG_DEPTH,
  parameter logic [N_BUGS-1:0] BUGS       = '0     // planted bugs, one bit each (cluster_pkg)
) (
  input  logic              clk,
  input  logic              rst_n,

  // host: load port and run control
  input  logic              load_we,
  input  load_sel_e         load_sel,
  input  tile_t             load_tile,
  input  logic [XLW-1:0]    load_len,       // load_wdata[XLW-1:0] (10:0 at AW = 10), for LOAD_XCHG_LEN
  input  logic [AW-1:0]     load_ff_base,   // load_wdata[AW-1:0] (9:0 at AW = 10), for LOAD_FF_BASE
  input  logic              row_we,
  input  logic              row_re,
  input  tile_t             row_tile,
  input  logic              start,
  output logic              busy,
  output logic              done,
  output logic              error,
  output logic [31:0]       cycles,

  // to the tiles
  output logic              ctrl_tile_start,
  output logic              ctrl_prog_we    [TILES],
  output logic [AW-1:0]     ctrl_ff_base    [TILES],

  // from the tiles
  input  logic              tile_done       [TILES],
  input  logic              tile_error      [TILES],

  // to and from cluster_exchange
  output logic              ctrl_xchg_we,   // write one table entry
  output logic              ctrl_len_we,    // write the table length
  output logic              ctrl_xchg_run,  // the exchange step is on
  input  logic              xchg_fin,       // the end marker left the copy pipeline
  input  logic              xchg_skip       // an entry named a tile at or above TILES
);

  logic             idle_load;
  logic             bad_load, bad_row, bad_len;
  logic [TILES-1:0] ended, ending;
  logic             all_ended;

  // ---- Loads, only while idle ----------------------------------------------------------------
  assign idle_load = load_we && !busy;
  for (genvar k = 0; k < TILES; k++) begin : g_load
    assign ctrl_prog_we[k] = idle_load && load_sel == LOAD_PROG && load_tile == TW'(k);
  end
  assign ctrl_xchg_we = idle_load && load_sel == LOAD_XCHG;
  assign ctrl_len_we  = idle_load && load_sel == LOAD_XCHG_LEN && !bad_len;

  assign bad_load = idle_load && (load_sel == LOAD_PROG || load_sel == LOAD_FF_BASE) &&
                    int'(load_tile) >= TILES;
  assign bad_len  = idle_load && load_sel == LOAD_XCHG_LEN && int'(load_len) > XCHG_DEPTH;
  assign bad_row  = (row_we || row_re) && !busy && int'(row_tile) >= TILES;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int k = 0; k < TILES; k++) ctrl_ff_base[k] <= '0;
    end else if (idle_load && load_sel == LOAD_FF_BASE) begin
      for (int k = 0; k < TILES; k++)
        if (load_tile == TW'(k)) ctrl_ff_base[k] <= load_ff_base;
    end
  end

  // ---- Run, wait, exchange -------------------------------------------------------------------
  assign ctrl_tile_start = start && !busy;

  // A tile has ended once its done has pulsed in this run. The planted bug BUG_FIRST_END starts
  // the exchange as soon as any one tile has ended.
  for (genvar k = 0; k < TILES; k++) begin : g_end
    assign ending[k] = ended[k] || tile_done[k];
  end
  assign all_ended = BUGS[BUG_FIRST_END] ? (|ending) : (&ending);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy          <= 1'b0;
      done          <= 1'b0;
      ended         <= '0;
      ctrl_xchg_run <= 1'b0;
      cycles        <= '0;
    end else begin
      done <= 1'b0;
      if (!busy && start) begin
        busy  <= 1'b1;
        ended <= '0;
      end else if (busy && !ctrl_xchg_run) begin
        ended <= ending;
        if (all_ended) ctrl_xchg_run <= 1'b1;
      end else if (ctrl_xchg_run && xchg_fin) begin
        ctrl_xchg_run <= 1'b0;
        busy          <= 1'b0;
        done          <= 1'b1;
        cycles        <= cycles + 32'd1;
      end
    end
  end

  // ---- Error: sticky until reset -------------------------------------------------------------
  // The planted bug BUG_ERR_AT_DONE takes a tile's error only in the clock of its done.
  logic tile_err_any;
  always_comb begin
    tile_err_any = 1'b0;
    for (int k = 0; k < TILES; k++)
      tile_err_any |= tile_error[k] && (BUGS[BUG_ERR_AT_DONE] ? tile_done[k] : 1'b1);
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) error <= 1'b0;
    else if (tile_err_any || bad_load || bad_row || bad_len || xchg_skip) error <= 1'b1;
  end

endmodule
