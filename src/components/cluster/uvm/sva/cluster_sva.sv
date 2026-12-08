// cluster_sva: assertions and cover points on the cluster, bound into every instance of it.
//
// The host protocol, no exchange read before every tile has ended, `error` sticky, the run length
// L + 9 + X + S + C and the row read latency. L and X are worked out here from the tile side
// (tile_start to each tile_done) and the load port, not from the exchange's own registers.
//
// The tile side: every rule src/components/tile/README.md puts on a tile's inputs, which the cluster must keep.
// No tile_sva runs where the cluster is tested alone, so they are checked here, on the cluster's
// own ports. A tile is taken to be busy, as its busy output would be, from the clock after
// tile_start to the clock before its tile_done (src/components/tile/README.md, Timing):
//
//   a_tile_one_access      one row access per clock: no tile_row_we and tile_row_re together
//   a_tile_quiet_while_busy  no row access and no program write while the tile is busy; the
//                          clock before tile_start and the clock of tile_done are allowed
//   a_tile_ff_base_steady  tile_cfg_ff_base steady from the clock before tile_start to the last
//                          busy clock
//   a_tile_ff_base_even    tile_cfg_ff_base even
//   a_tile_start_idle      tile_start only while the tile is idle
//   a_tile_error_seen      a tile's error high sets the cluster's error in the next clock
//
// Cover points the test plan lists are also counted here (n_* below). Under UVM each count goes
// into uvm_config_db (scope "cluster_sva", the cover point's name) when it changes; the tests
// print the counts and rows_closure_test fails if one is 0.
`ifdef LANESIM_UVM
  `define CLUSTER_SVA_ERR(msg) `uvm_error("CLUSTER_SVA", msg)
`else
  `define CLUSTER_SVA_ERR(msg) $error("CLUSTER_SVA: %s", msg);
`endif

module cluster_sva
  import tile_pkg::*;
  import cluster_pkg::*;
`ifdef LANESIM_UVM
  import uvm_pkg::*;
`endif
#(
  parameter int TILES      = 2,
  parameter int XCHG_DEPTH = DEFAULT_XCHG_DEPTH
) (
  input logic        clk,
  input logic        rst_n,
  input logic        load_we,
  input load_sel_e   load_sel,
  input logic [LW-1:0] load_wdata,
  input logic        row_we,
  input logic        row_re,
  input tile_t       row_tile,
  input logic        row_rvalid,
  input logic [DEFAULT_LANES-1:0] row_rdata,
  input logic        start,
  input logic        busy,
  input logic        done,
  input logic        error,
  input logic [31:0] cycles,
  input logic        tile_start,
  input logic        xchg_stall,
  input logic        tile_prog_we [TILES],
  input logic [AW-1:0] tile_cfg_ff_base [TILES],
  input logic        tile_row_we [TILES],
  input logic        tile_row_re [TILES],
  input logic        tile_done [TILES],
  input logic        tile_error [TILES]
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  // ---- Host protocol -------------------------------------------------------------------------
  a_start_only_when_idle: assert property (start |-> !busy)
    else `CLUSTER_SVA_ERR("start pulsed while the cluster was running")
  a_no_host_access_while_busy: assert property (busy |-> !row_we && !row_re && !load_we)
    else `CLUSTER_SVA_ERR("the host loaded or touched a row while the cluster was running")
  // Every read is answered, also one of a tile at or above TILES (with 0).
  a_read_latency: assert property (row_re && !busy |-> ##HOST_RD_LAT row_rvalid)
    else `CLUSTER_SVA_ERR($sformatf("row_rvalid did not follow row_re by exactly %0d clocks", HOST_RD_LAT))
  a_rvalid_has_a_cause: assert property (row_rvalid |-> $past(row_re && !busy, HOST_RD_LAT))
    else `CLUSTER_SVA_ERR($sformatf("row_rvalid without a read %0d clocks earlier", HOST_RD_LAT))
  a_missing_tile_reads_0: assert property (row_re && !busy && int'(row_tile) >= TILES
                                           |-> ##HOST_RD_LAT row_rdata == '0)
    else `CLUSTER_SVA_ERR("a read of a tile at or above TILES was not answered with 0")

  // ---- Run control ---------------------------------------------------------------------------
  a_done_is_one_pulse: assert property (done |=> !done)
    else `CLUSTER_SVA_ERR("done stayed high for more than one clock")
  a_done_means_idle: assert property (done |-> !busy)
    else `CLUSTER_SVA_ERR("done pulsed while the cluster was still busy")
  a_error_sticky: assert property (error |=> error)
    else `CLUSTER_SVA_ERR("error fell without a reset")
  a_cycles_count_runs: assert property (done |-> cycles == $past(cycles) + 32'd1)
    else `CLUSTER_SVA_ERR("cycles did not go up by one at done")
  a_tiles_start_together: assert property (start && !busy |-> tile_start)
    else `CLUSTER_SVA_ERR("start did not reach the tiles")

  // ---- The tile side: the rules of a tile's inputs ------------------------------------------
  // t_run[k]: tile k got tile_start and has not pulsed tile_done since. It is busy while t_run[k]
  // is set and tile_done[k] is low.
  logic t_run [TILES];
  logic t_busy [TILES];
  always_comb for (int k = 0; k < TILES; k++) t_busy[k] = t_run[k] && !tile_done[k];
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int k = 0; k < TILES; k++) t_run[k] <= 1'b0;
    end else begin
      for (int k = 0; k < TILES; k++)
        if (tile_start)        t_run[k] <= 1'b1;
        else if (tile_done[k]) t_run[k] <= 1'b0;
    end
  end

  for (genvar k = 0; k < TILES; k++) begin : g_tile
    // The exchange stalls rather than read and write one tile in the same clock.
    a_tile_one_access: assert property (!(tile_row_we[k] && tile_row_re[k]))
      else `CLUSTER_SVA_ERR($sformatf("tile %0d was read and written in the same clock", k))
    a_tile_quiet_while_busy: assert property (t_busy[k] |-> !tile_row_we[k] && !tile_row_re[k] && !tile_prog_we[k])
      else `CLUSTER_SVA_ERR($sformatf("tile %0d was written, read or loaded while it ran", k))
    a_tile_ff_base_steady: assert property (tile_start || t_busy[k] |-> $stable(tile_cfg_ff_base[k]))
      else `CLUSTER_SVA_ERR($sformatf("tile %0d: its first flip-flop row changed at tile_start or during its run", k))
    a_tile_ff_base_even: assert property (!tile_cfg_ff_base[k][0])
      else `CLUSTER_SVA_ERR($sformatf("tile %0d: its first flip-flop row is odd", k))
    a_tile_start_idle: assert property (tile_start |-> !t_busy[k])
      else `CLUSTER_SVA_ERR($sformatf("tile %0d got tile_start while it ran", k))

    // cluster_ctrl registers the OR of every tile_error into error: one clock later.
    a_tile_error_seen: assert property (tile_error[k] |=> error)
      else `CLUSTER_SVA_ERR($sformatf("tile %0d raised error and the cluster's error was not high in the next clock", k))

    c_tile_access_before_start: cover property ((tile_row_we[k] || tile_row_re[k]) ##1 tile_start);
    c_tile_error_in_run:        cover property ($rose(tile_error[k]) && t_busy[k]);
    c_tile_error_at_done:       cover property ($rose(tile_error[k]) && tile_done[k]);
  end

  // ---- Counts of the cover points the test plan lists ---------------------------------------
  // Not cleared by reset: they count over the whole test.
  logic        acc_q [TILES], err_q [TILES];
  int unsigned hit_before_start, hit_error_in_run, hit_error_at_done;
  int unsigned n_tile_access_before_start = 0, n_tile_error_in_run = 0, n_tile_error_at_done = 0;
  always_comb begin
    hit_before_start = 0;
    hit_error_in_run = 0;
    hit_error_at_done = 0;
    for (int k = 0; k < TILES; k++) begin
      if (acc_q[k] && tile_start)                   hit_before_start++;
      if (tile_error[k] && !err_q[k] && t_busy[k])  hit_error_in_run++;
      if (tile_error[k] && !err_q[k] && tile_done[k]) hit_error_at_done++;
    end
  end
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      for (int k = 0; k < TILES; k++) begin
        acc_q[k] <= 1'b0;
        err_q[k] <= 1'b0;
      end
    end else begin
      for (int k = 0; k < TILES; k++) begin
        acc_q[k] <= tile_row_we[k] || tile_row_re[k];
        err_q[k] <= tile_error[k];
      end
      n_tile_access_before_start <= n_tile_access_before_start + hit_before_start;
      n_tile_error_in_run        <= n_tile_error_in_run + hit_error_in_run;
      n_tile_error_at_done       <= n_tile_error_at_done + hit_error_at_done;
    end
  end
`ifdef LANESIM_UVM
  always @(n_tile_access_before_start)
    uvm_config_db #(int unsigned)::set(null, "cluster_sva", "c_tile_access_before_start", n_tile_access_before_start);
  always @(n_tile_error_at_done)
    uvm_config_db #(int unsigned)::set(null, "cluster_sva", "c_tile_error_at_done", n_tile_error_at_done);
  always @(n_tile_error_in_run)
    uvm_config_db #(int unsigned)::set(null, "cluster_sva", "c_tile_error_in_run", n_tile_error_in_run);
`endif

  // ---- The wait: no exchange read before every tile has ended its run ------------------------
  logic [TILES-1:0] ended;
  logic             all_ended, xchg_reads;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) ended <= '0;
    else if (start && !busy) ended <= '0;
    else for (int k = 0; k < TILES; k++) if (tile_done[k]) ended[k] <= 1'b1;
  end
  always_comb begin
    xchg_reads = 1'b0;
    for (int k = 0; k < TILES; k++) xchg_reads |= busy && tile_row_re[k];
  end
  assign all_ended = &ended;
  a_wait_for_all_tiles: assert property (xchg_reads |-> all_ended)
    else `CLUSTER_SVA_ERR($sformatf("the exchange read a row before every tile had ended (ended = %b)",
                                    ended))

  // ---- Run length: L + 9 + X + S + C clocks of busy -------------------------------------------
  // L + 9 is the longest tile's busy time: a tile is busy from the clock after tile_start to the
  // clock before its tile_done (src/components/tile/README.md, Timing). X is the table length the host loaded. S
  // is the number of clocks the exchange's read slot waited.
  int unsigned tile_clocks [TILES];
  int unsigned busy_clocks, stalls, x_len;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy_clocks <= 0;
      stalls      <= 0;
      x_len       <= 0;
      for (int k = 0; k < TILES; k++) tile_clocks[k] <= 0;
    end else begin
      if (load_we && !busy && load_sel == LOAD_XCHG_LEN && int'(load_wdata[XLW-1:0]) <= XCHG_DEPTH)
        x_len <= int'(load_wdata[XLW-1:0]);
      if (tile_start) begin
        busy_clocks <= 0;
        stalls      <= 0;
        for (int k = 0; k < TILES; k++) tile_clocks[k] <= 0;
      end else begin
        if (busy)       busy_clocks <= busy_clocks + 1;
        if (xchg_stall) stalls      <= stalls + 1;
        for (int k = 0; k < TILES; k++) if (t_busy[k]) tile_clocks[k] <= tile_clocks[k] + 1;
      end
    end
  end
  function automatic int unsigned longest();
    longest = 0;
    for (int k = 0; k < TILES; k++) if (tile_clocks[k] > longest) longest = tile_clocks[k];
  endfunction
  a_run_length: assert property (done |-> busy_clocks == longest() + x_len + stalls + RUN_C)
    else `CLUSTER_SVA_ERR($sformatf("a run took %0d clocks of busy, not L + 9 + X + S + C = %0d + %0d + %0d + %0d",
                                    busy_clocks, longest(), x_len, stalls, RUN_C))

  c_stall:     cover property (xchg_stall);
  c_long_stall: cover property (xchg_stall ##1 xchg_stall ##1 xchg_stall);
  c_host_read: cover property (row_rvalid);
endmodule

bind cluster cluster_sva #(.TILES(TILES), .XCHG_DEPTH(XCHG_DEPTH)) u_cluster_sva (.*);
