// tile_v2_sva: assertions and cover points on the v2 pipeline, bound into every lanesim_tile_v2.
//
// The scoreboards check WHAT the tile computes; these check HOW: the host protocol, that a run
// takes exactly as long as the pipeline says, that the bank flips only when EDGE leaves WB, that
// nothing is left in flight when the tile says it is idle, and (for any bypass path switched off)
// that the program never reads a row that the missing path would have had to forward. The cover points record which bypass paths the
// tests actually used, per source slot.
//
// Failures are UVM errors when compiled with UVM (LANESIM_UVM defined), $error otherwise, so the
// same file works in the UVM testbench and in the plain lockstep bench.
`ifdef LANESIM_UVM
  `define V2_SVA_ERR(msg) `uvm_error("TILE_SVA", msg)
`else
  `define V2_SVA_ERR(msg) $error("TILE_SVA: %s", msg);
`endif

module lanesim_tile_v2_sva
  import lanesim_pkg::*;
`ifdef LANESIM_UVM
  import uvm_pkg::*;
`endif
#(
  parameter logic [2:0] BYPASS = 3'b111,
  parameter int TT_COPIES = 4
) (
  input logic          clk,
  input logic          rst_n,
  input logic [AW-1:0] cfg_ff_base,
  input logic          prog_we,
  input logic          row_we,
  input logic          row_re,
  input logic          row_rvalid,
  input logic          start,
  input logic          busy,
  input logic          done,
  input logic          bank,
  input logic          fetching,
  input logic          if_valid,
  input instr_t        if_ir,
  input logic          dec_valid,
  input logic          rd_valid,
  input logic          ex_valid,
  input logic          ex_wr,
  input logic [15:0]   ex_tt [TT_COPIES],
  input logic [AW-1:0] ex_src [4],
  input logic          wb_valid,
  input logic          wb_wr,
  input logic          wb_edge,
  input logic          wb_stop,
  input logic [AW-1:0] wb_dst,
  input logic          wb1_wr,
  input logic [AW-1:0] wb1_dst,
  input logic          wb2_wr,
  input logic [AW-1:0] wb2_dst
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  // ---- Host protocol -------------------------------------------------------------------------
  a_start_only_when_idle: assert property (start |-> !busy)
    else `V2_SVA_ERR("start pulsed while the tile was running")
  a_no_host_access_while_busy: assert property (busy |-> !row_we && !row_re && !prog_we)
    else `V2_SVA_ERR("the host touched a row or the program while the tile was running")
  a_read_latency_2: assert property (row_re && !busy |-> ##2 row_rvalid)
    else `V2_SVA_ERR("row_rvalid did not follow row_re by exactly 2 clocks")
  a_rvalid_has_a_cause: assert property (row_rvalid |-> $past(row_re && !busy, 2))
    else `V2_SVA_ERR("row_rvalid without a read 2 clocks earlier")

  // ---- Run control ---------------------------------------------------------------------------
  a_done_is_one_pulse: assert property (done |=> !done)
    else `V2_SVA_ERR("done stayed high for more than one clock")
  a_done_means_idle: assert property (done |-> !busy)
    else `V2_SVA_ERR("done pulsed while the tile was still busy")
  a_start_starts: assert property (start && !busy |=> busy && fetching)
    else `V2_SVA_ERR("start did not start the run")
  a_idle_pipeline_empty: assert property (!busy |-> !fetching && !if_valid && !dec_valid && !rd_valid && !ex_valid && !wb_valid)
    else `V2_SVA_ERR("the tile is idle with instructions still in the pipeline")
  a_run_ends_at_wb: assert property (busy && wb_valid && (wb_edge || wb_stop) |=> !busy && done)
    else `V2_SVA_ERR("EDGE (or the end of program memory) left WB without ending the run")
  a_bank_flips_only_at_edge: assert property ($changed(bank) |-> $past(busy && wb_valid && wb_edge))
    else `V2_SVA_ERR("the bank changed without an EDGE in WB")
  a_edge_flips_bank: assert property (busy && wb_valid && wb_edge |=> $changed(bank))
    else `V2_SVA_ERR("EDGE left WB without flipping the bank")

  // A run of N issued instructions (EDGE included) keeps the tile busy for N + 5 clocks:
  // N issue slots, then the 5 stages behind PC drain.
  int unsigned issued, busy_clocks;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      issued      <= 0;
      busy_clocks <= 0;
    end else if (start && !busy) begin
      issued      <= 0;
      busy_clocks <= 0;
    end else begin
      if (if_valid) issued      <= issued + 1;
      if (busy)     busy_clocks <= busy_clocks + 1;
    end
  end
  a_run_length: assert property (done |-> busy_clocks == issued + 5)
    else `V2_SVA_ERR($sformatf("a run of %0d instructions took %0d clocks, not %0d",
                               issued, busy_clocks, issued + 5))

  // ---- Datapath rules --------------------------------------------------------------------------
  a_ff_writes_use_next_bank: assert property (if_valid && if_ir.op == OP_LUT && if_ir.dst.addr >= cfg_ff_base |-> if_ir.dst.nb)
    else `V2_SVA_ERR($sformatf("a LUT writes flip-flop row %0d with nb = 0", if_ir.dst.addr))
  a_ff_base_even: assert property (!cfg_ff_base[0])
    else `V2_SVA_ERR("ff_base must be even so flip-flop rows pair up")

  for (genvar c = 1; c < TT_COPIES; c++) begin : g_tt
    a_tt_copies_agree: assert property (ex_valid |-> ex_tt[c] == ex_tt[0])
      else `V2_SVA_ERR($sformatf("truth-table copy %0d disagrees with copy 0", c))
  end

  // ---- Hazards and the bypass ------------------------------------------------------------------
  for (genvar k = 0; k < 4; k++) begin : g_src
    logic hit1, hit2, hit3;
    assign hit1 = ex_valid && ex_wr && wb_valid && wb_wr && wb_dst == ex_src[k];
    assign hit2 = ex_valid && ex_wr && wb1_wr && wb1_dst == ex_src[k];
    assign hit3 = ex_valid && ex_wr && wb2_wr && wb2_dst == ex_src[k];

    // The youngest in-flight write is the one the source needs.
    logic need1, need2, need3;
    assign need1 = hit1;
    assign need2 = hit2 && !hit1;
    assign need3 = hit3 && !hit1 && !hit2;

    c_bypass_1: cover property (need1);
    c_bypass_2: cover property (need2);
    c_bypass_3: cover property (need3);

    // A path that is switched off must never be needed: the read would see a stale row.
    a_no_hazard: assert property (!(need1 && !BYPASS[0]) && !(need2 && !BYPASS[1]) && !(need3 && !BYPASS[2]))
      else `V2_SVA_ERR($sformatf("source %0d reads row %0d %0d slot(s) after it was written, and that bypass path is off",
                                 k, ex_src[k], need1 ? 1 : need2 ? 2 : 3))
  end

  c_edge:       cover property (busy && wb_valid && wb_edge);
  c_ran_off:    cover property (busy && wb_valid && wb_stop);
  c_host_read:  cover property (row_rvalid);
endmodule

bind lanesim_tile_v2 lanesim_tile_v2_sva #(.BYPASS(BYPASS), .TT_COPIES(TT_COPIES)) u_v2_sva (.*);
