// tile_sva: assertions and cover points on the tile, bound into every instance of it.
//
// Host protocol, the row port's read latency and its share of the memory banks, run length,
// bank flips, an idle pipeline is empty, a source outside its bank raises error, and the
// read-after-write rule: a read fewer than MIN_DIST slots after its write raises error, error
// from the check has such a read behind it, and a read MIN_DIST to 5 slots after its write takes
// the forwarded result, only then. The distance is worked out here independently of the tile's
// own compare logic: a history of the last 5 issued slots and the rows they wrote, checked
// against each source in DEC2.
`ifdef LANESIM_UVM
  `define TILE_SVA_ERR(msg) `uvm_error("TILE_SVA", msg)
`else
  `define TILE_SVA_ERR(msg) $error("TILE_SVA: %s", msg);
`endif

module tile_sva
  import tile_pkg::*;
`ifdef LANESIM_UVM
  import uvm_pkg::*;
`endif
#(
  parameter int MIN_DIST  = DEFAULT_MIN_DIST,
  parameter int TT_COPIES = 4
) (
  input logic          clk,
  input logic          rst_n,
  input logic [AW-1:0] cfg_ff_base,
  input logic          prog_we,
  input logic          row_we,
  input logic          row_re,
  input logic          row_rvalid,
  input logic          row_t_host,
  input logic          start,
  input logic          busy,
  input logic          done,
  input logic          error,
  input logic          bank,
  input logic          fetching,
  input logic          if1_valid,
  input logic          if2_valid,
  input instr_t        if2_ir,
  input logic          dec1_valid,
  input logic          dec2_valid,
  input logic          dec2_wr,
  input logic [AW-1:0] dec2_psrc [4],
  input logic [AW-1:0] dec2_pdst,
  input logic          rd1_valid,
  input logic          rd2_valid,
  input logic          op_valid,
  input logic          ex_valid,
  input logic [15:0]   ex_tt [TT_COPIES],
  input logic          wb_valid,
  input logic          wb_wr,
  input logic          wb_edge,
  input logic          wb_stop,
  input logic          wb_close,
  input logic [31:0]   cycles,
  input logic [31:0]   cycles_next,
  // the tile's forwarding selects, by source: rd2_hit (d = 3, 4, 5, reader in RD2), op_hit
  // (d = 2, reader in OP), ex_hit (d = 1, reader in EX)
  input logic [2:0]    fwd_rd2 [4],
  input logic          fwd_op [4],
  input logic          fwd_ex [4]
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  // ---- Host protocol -------------------------------------------------------------------------
  a_start_only_when_idle: assert property (start |-> !busy)
    else `TILE_SVA_ERR("start pulsed while the tile was running")
  a_no_host_access_while_busy: assert property (busy |-> !row_we && !row_re && !prog_we)
    else `TILE_SVA_ERR("the host touched a row or the program while the tile was running")
  a_read_latency: assert property (row_re && !busy |-> ##ROW_RD_LAT row_rvalid)
    else `TILE_SVA_ERR($sformatf("row_rvalid did not follow row_re by exactly %0d clocks", ROW_RD_LAT))
  a_rvalid_has_a_cause: assert property (row_rvalid |-> $past(row_re && !busy, ROW_RD_LAT))
    else `TILE_SVA_ERR($sformatf("row_rvalid without a read %0d clocks earlier", ROW_RD_LAT))

  // The row port's stage T and the pipeline share the memory banks. A host access taken in the
  // clock before start reaches T before the first instruction reaches DEC2, and one taken after
  // done finds the pipeline empty: T never holds an access while the pipeline reads (DEC2) or
  // writes (WB).
  a_row_port_no_clash: assert property (!(row_t_host && (dec2_valid || (wb_valid && wb_wr))))
    else `TILE_SVA_ERR("the row port's stage T and the pipeline used the memory banks in the same clock")
  c_access_before_start: cover property ((row_we || row_re) && !busy ##1 start && !busy);
  c_access_after_done:   cover property (done && (row_we || row_re));

  // ---- Run control ---------------------------------------------------------------------------
  a_done_is_one_pulse: assert property (done |=> !done)
    else `TILE_SVA_ERR("done stayed high for more than one clock")
  a_done_means_idle: assert property (done |-> !busy)
    else `TILE_SVA_ERR("done pulsed while the tile was still busy")
  a_start_starts: assert property (start && !busy |=> busy && fetching)
    else `TILE_SVA_ERR("start did not start the run")
  a_idle_pipeline_empty: assert property (!busy |-> !fetching && !if1_valid && !if2_valid &&
                                          !dec1_valid && !dec2_valid && !rd1_valid && !rd2_valid &&
                                          !op_valid && !ex_valid && !wb_valid)
    else `TILE_SVA_ERR("the tile is idle with instructions still in the pipeline")
  a_run_ends_at_wb: assert property (busy && wb_valid && (wb_edge || wb_stop) |=> !busy && done)
    else `TILE_SVA_ERR("EDGE (or the end of program memory) left WB without ending the run")
  a_bank_flips_only_at_edge: assert property ($changed(bank) |-> $past(busy && wb_valid && wb_edge))
    else `TILE_SVA_ERR("the bank changed without an EDGE in WB")
  a_edge_flips_bank: assert property (busy && wb_valid && wb_edge |=> $changed(bank))
    else `TILE_SVA_ERR("EDGE left WB without flipping the bank")

  // A run of N issued instructions keeps the tile busy for N + 9 clocks: N issue slots, then the
  // 9 stages behind PC drain.
  int unsigned issued, busy_clocks;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      issued      <= 0;
      busy_clocks <= 0;
    end else if (start && !busy) begin
      issued      <= 0;
      busy_clocks <= 0;
    end else begin
      if (if2_valid) issued      <= issued + 1;
      if (busy)      busy_clocks <= busy_clocks + 1;
    end
  end
  a_run_length: assert property (done |-> busy_clocks == issued + 9)
    else `TILE_SVA_ERR($sformatf("a run of %0d instructions took %0d clocks, not %0d",
                               issued, busy_clocks, issued + 9))

  // ---- Datapath rules --------------------------------------------------------------------------
  a_ff_writes_use_next_bank: assert property (if2_valid && if2_ir.op == OP_LUT && if2_ir.dst.addr >= cfg_ff_base |-> if2_ir.dst.nb)
    else `TILE_SVA_ERR($sformatf("a LUT writes flip-flop row %0d with nb = 0", if2_ir.dst.addr))
  a_ff_base_stable: assert property (start || busy |-> $stable(cfg_ff_base))
    else `TILE_SVA_ERR("cfg_ff_base changed at start or during a run (the tile loads its compare tables while idle)")
  a_ff_base_even: assert property (!cfg_ff_base[0])
    else `TILE_SVA_ERR("ff_base must be even so flip-flop rows pair up")

  // The bank rule: source k of a LUT reads a row of bank k. A program that breaks it is the
  // compiler's bug, not the tile's; what the tile must do is raise error, three clocks later (the
  // check is in DEC1, error is set from DEC2), and keep it.
  logic bad_bank;
  assign bad_bank = if2_valid && if2_ir.op == OP_LUT &&
                    (if2_ir.src0.addr[2:1] != 2'd0 || if2_ir.src1.addr[2:1] != 2'd1 ||
                     if2_ir.src2.addr[2:1] != 2'd2 || if2_ir.src3.addr[2:1] != 2'd3);
  a_bad_bank_flagged: assert property (bad_bank |-> ##3 error)
    else `TILE_SVA_ERR("a LUT read a source outside its bank and error did not go up")
  c_bad_bank: cover property (bad_bank);

  // The cycle counter's next value is worked out ahead of time; it must be ready at every EDGE.
  a_cycles_next_ready: assert property (busy && wb_valid && wb_edge |-> cycles_next == cycles + 1)
    else `TILE_SVA_ERR("the cycle counter's precomputed next value was not ready at EDGE")

  for (genvar c = 1; c < TT_COPIES; c++) begin : g_tt
    a_tt_copies_agree: assert property (ex_valid |-> ex_tt[c] == ex_tt[0])
      else `TILE_SVA_ERR($sformatf("truth-table copy %0d disagrees with copy 0", c))
  end

  // ---- Hazards and forwarding ------------------------------------------------------------------
  // hist[j] is the slot issued j + 1 slots before the one in DEC2: did it write, and which row.
  // Slots are clocks while a run is going, so a shift per clock is a shift per slot.
  logic          hist_wr  [5];
  logic [AW-1:0] hist_dst [5];
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      hist_wr <= '{default: 1'b0};
    end else begin
      hist_wr[0]  <= dec2_valid && dec2_wr;
      hist_dst[0] <= dec2_pdst;
      for (int j = 1; j < 5; j++) begin
        hist_wr[j]  <= hist_wr[j - 1];
        hist_dst[j] <= hist_dst[j - 1];
      end
    end
  end

  // A reader in DEC2 is d slots behind a writer when hist[d-1] holds it. From DEC2, the reader
  // reaches RD2 in 2 clocks, OP in 3, EX in 4, and error is set 6 clocks later (the check's hit
  // reaches WB in 5, then tile_ctrl).
  logic live;
  assign live = dec2_valid && dec2_wr;
  logic close_k [4];

  for (genvar k = 0; k < 4; k++) begin : g_src
    // age: the youngest in-flight write to this source's row is age slots old (0: none)
    int unsigned age;
    always_comb begin
      age = 0;
      for (int j = 4; j >= 0; j--)
        if (hist_wr[j] && hist_dst[j] == dec2_psrc[k]) age = j + 1;
    end
    logic close, fwd;
    assign close      = live && age != 0 && age < MIN_DIST;
    assign fwd        = live && age != 0 && age >= MIN_DIST;
    assign close_k[k] = close;

    a_close_read_flagged: assert property (close |-> ##6 error)
      else `TILE_SVA_ERR($sformatf("source %0d read a row fewer than MIN_DIST = %0d slots after it was written and error did not go up",
                                 k, MIN_DIST))

    for (genvar d = 1; d <= FWD_REACH; d++) begin : g_d
      if (d < MIN_DIST) begin : g_close
        c_close: cover property (close && age == d);
      end else begin : g_fwd
        c_fwd: cover property (fwd && age == d);
      end
      // A legal read in forwarding reach takes the youngest write: the select for its distance
      // is set when the reader gets to the stage with that mux. Below MIN_DIST no select is ever
      // set.
      if (d >= 3) begin : g_rd2
        if (d >= MIN_DIST) begin : g_used
          a_fwd_used: assert property (fwd && age == d |-> ##2 fwd_rd2[k][d - 3])
            else `TILE_SVA_ERR($sformatf("source %0d: a read %0d slots after its write did not take the forwarded result", k, d))
        end else begin : g_none
          a_no_fwd: assert property (!fwd_rd2[k][d - 3])
            else `TILE_SVA_ERR($sformatf("source %0d: forwarding at distance %0d, below MIN_DIST = %0d", k, d, MIN_DIST))
        end
      end else if (d == 2) begin : g_op
        if (d >= MIN_DIST) begin : g_used
          a_fwd_used: assert property (fwd && age == d |-> ##3 fwd_op[k])
            else `TILE_SVA_ERR($sformatf("source %0d: a read 2 slots after its write did not take the forwarded result", k))
        end else begin : g_none
          a_no_fwd: assert property (!fwd_op[k])
            else `TILE_SVA_ERR($sformatf("source %0d: forwarding at distance 2, below MIN_DIST = %0d", k, MIN_DIST))
        end
      end else begin : g_ex
        if (d >= MIN_DIST) begin : g_used
          a_fwd_used: assert property (fwd && age == d |-> ##4 fwd_ex[k])
            else `TILE_SVA_ERR($sformatf("source %0d: a read 1 slot after its write did not take the forwarded result", k))
        end else begin : g_none
          a_no_fwd: assert property (!fwd_ex[k])
            else `TILE_SVA_ERR($sformatf("source %0d: forwarding at distance 1, below MIN_DIST = %0d", k, MIN_DIST))
        end
      end
    end
  end

  // The check sets error only for a LUT that read a row too soon: never for a legal distance, a
  // NOP, EDGE or an empty slot.
  a_close_has_a_cause: assert property (wb_close |-> $past(close_k[0] || close_k[1] || close_k[2] || close_k[3], 5))
    else `TILE_SVA_ERR("the read-after-write check fired for an instruction that did not read a row too soon")

  c_edge:       cover property (busy && wb_valid && wb_edge);
  c_ran_off:    cover property (busy && wb_valid && wb_stop);
  c_host_read:  cover property (row_rvalid);
endmodule

bind tile tile_sva #(.MIN_DIST(MIN_DIST), .TT_COPIES(TT_COPIES)) u_sva (
  .*, .fwd_rd2(u_read.rd2_hit), .fwd_op(u_read.op_hit), .fwd_ex(u_execute.ex_hit));
