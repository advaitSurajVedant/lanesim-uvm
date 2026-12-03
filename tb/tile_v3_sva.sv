// tile_v3_sva: assertions and cover points on the v3 pipeline, bound into every lanesim_tile_v3.
//
// The same checks as tile_v2_sva (host protocol, run length, bank, idle pipeline), adjusted for
// 10 stages, plus v3's own rules: a source outside its bank raises error, and for every forwarding path
// that is switched off, no source ever needs it. The need is worked out here independently of the
// tile's own compare logic: a history of the last 5 issued slots and the rows they wrote, checked
// against each source when it enters RD1.
`ifdef LANESIM_UVM
  `define V3_SVA_ERR(msg) `uvm_error("TILE_SVA", msg)
`else
  `define V3_SVA_ERR(msg) $error("TILE_SVA: %s", msg);
`endif

module lanesim_tile_v3_sva
  import lanesim_pkg::*;
`ifdef LANESIM_UVM
  import uvm_pkg::*;
`endif
#(
  parameter logic [4:0] FWD = 5'b11111,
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
  input logic          wb_edge,
  input logic          wb_stop,
  input logic [31:0]   cycles,
  input logic [31:0]   cycles_next
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  default clocking cb @(posedge clk); endclocking
  default disable iff (!rst_n);

  // ---- Host protocol -------------------------------------------------------------------------
  a_start_only_when_idle: assert property (start |-> !busy)
    else `V3_SVA_ERR("start pulsed while the tile was running")
  a_no_host_access_while_busy: assert property (busy |-> !row_we && !row_re && !prog_we)
    else `V3_SVA_ERR("the host touched a row or the program while the tile was running")
  a_read_latency_2: assert property (row_re && !busy |-> ##2 row_rvalid)
    else `V3_SVA_ERR("row_rvalid did not follow row_re by exactly 2 clocks")
  a_rvalid_has_a_cause: assert property (row_rvalid |-> $past(row_re && !busy, 2))
    else `V3_SVA_ERR("row_rvalid without a read 2 clocks earlier")

  // ---- Run control ---------------------------------------------------------------------------
  a_done_is_one_pulse: assert property (done |=> !done)
    else `V3_SVA_ERR("done stayed high for more than one clock")
  a_done_means_idle: assert property (done |-> !busy)
    else `V3_SVA_ERR("done pulsed while the tile was still busy")
  a_start_starts: assert property (start && !busy |=> busy && fetching)
    else `V3_SVA_ERR("start did not start the run")
  a_idle_pipeline_empty: assert property (!busy |-> !fetching && !if1_valid && !if2_valid &&
                                          !dec1_valid && !dec2_valid && !rd1_valid && !rd2_valid &&
                                          !op_valid && !ex_valid && !wb_valid)
    else `V3_SVA_ERR("the tile is idle with instructions still in the pipeline")
  a_run_ends_at_wb: assert property (busy && wb_valid && (wb_edge || wb_stop) |=> !busy && done)
    else `V3_SVA_ERR("EDGE (or the end of program memory) left WB without ending the run")
  a_bank_flips_only_at_edge: assert property ($changed(bank) |-> $past(busy && wb_valid && wb_edge))
    else `V3_SVA_ERR("the bank changed without an EDGE in WB")
  a_edge_flips_bank: assert property (busy && wb_valid && wb_edge |=> $changed(bank))
    else `V3_SVA_ERR("EDGE left WB without flipping the bank")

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
    else `V3_SVA_ERR($sformatf("a run of %0d instructions took %0d clocks, not %0d",
                               issued, busy_clocks, issued + 9))

  // ---- Datapath rules --------------------------------------------------------------------------
  a_ff_writes_use_next_bank: assert property (if2_valid && if2_ir.op == OP_LUT && if2_ir.dst.addr >= cfg_ff_base |-> if2_ir.dst.nb)
    else `V3_SVA_ERR($sformatf("a LUT writes flip-flop row %0d with nb = 0", if2_ir.dst.addr))
  a_ff_base_stable: assert property (start || busy |-> $stable(cfg_ff_base))
    else `V3_SVA_ERR("cfg_ff_base changed at start or during a run (v3 loads its compare tables while idle)")
  a_ff_base_even: assert property (!cfg_ff_base[0])
    else `V3_SVA_ERR("ff_base must be even so flip-flop rows pair up")

  // The bank rule of v3: source k of a LUT reads a row of bank k. A program that breaks it is the
  // compiler's bug, not the tile's; what the tile must do is raise error, three clocks later (the
  // check is in DEC1, error is set from DEC2), and keep it.
  logic bad_bank;
  assign bad_bank = if2_valid && if2_ir.op == OP_LUT &&
                    (if2_ir.src0.addr[2:1] != 2'd0 || if2_ir.src1.addr[2:1] != 2'd1 ||
                     if2_ir.src2.addr[2:1] != 2'd2 || if2_ir.src3.addr[2:1] != 2'd3);
  a_bad_bank_flagged: assert property (bad_bank |-> ##3 error)
    else `V3_SVA_ERR("a LUT read a source outside its bank and error did not go up")
  c_bad_bank: cover property (bad_bank);

  // The cycle counter's next value is worked out ahead of time; it must be ready at every EDGE.
  a_cycles_next_ready: assert property (busy && wb_valid && wb_edge |-> cycles_next == cycles + 1)
    else `V3_SVA_ERR("the cycle counter's precomputed next value was not ready at EDGE")

  for (genvar c = 1; c < TT_COPIES; c++) begin : g_tt
    a_tt_copies_agree: assert property (ex_valid |-> ex_tt[c] == ex_tt[0])
      else `V3_SVA_ERR($sformatf("truth-table copy %0d disagrees with copy 0", c))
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

  for (genvar k = 0; k < 4; k++) begin : g_src
    // need[d-1]: the youngest in-flight write to this source's row is d slots old (d = 1..5)
    logic [4:0] need;
    always_comb begin
      need = '0;
      for (int j = 0; j < 5; j++)
        if (hist_wr[j] && hist_dst[j] == dec2_psrc[k] && need == '0) need[j] = 1'b1;
    end
    logic live;
    assign live = dec2_valid && dec2_wr;

    c_fwd_1: cover property (live && need[0]);
    c_fwd_2: cover property (live && need[1]);
    c_fwd_3: cover property (live && need[2]);
    c_fwd_4: cover property (live && need[3]);
    c_fwd_5: cover property (live && need[4]);

    a_no_hazard: assert property (!(live && |(need & ~FWD)))
      else `V3_SVA_ERR($sformatf("source %0d reads row %0d %0d slot(s) after it was written, and that forwarding path is off",
                                 k, dec2_psrc[k], need[0] ? 1 : need[1] ? 2 : need[2] ? 3 : need[3] ? 4 : 5))
  end

  c_edge:       cover property (busy && wb_valid && wb_edge);
  c_ran_off:    cover property (busy && wb_valid && wb_stop);
  c_host_read:  cover property (row_rvalid);
endmodule

bind lanesim_tile_v3 lanesim_tile_v3_sva #(.FWD(FWD), .TT_COPIES(TT_COPIES)) u_v3_sva (.*);
