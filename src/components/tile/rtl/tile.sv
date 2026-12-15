// tile: the LaneSim tile. Runs a program of LUT instructions on LANES tests at once.
//
// src/components/tile/README.md is the specification: the host port, the instruction set, the bank rules and
// the timing. This file only connects the stages; each module's header says what it does.
//
//   stage  module         does
//   -----  -------------  --------------------------------------------------------------------
//   PC     tile_fetch     program RAM address
//   IF1                   program RAM access
//   IF2                   opcode decoded; EDGE or the last word stops the fetch
//   DEC1   tile_decode    row fields compared with ff_base; memory bank check
//   DEC2                  physical rows; state memory read addresses
//   RD1    tile_read      state memory access
//   RD2                   state memory output; forward results 3, 4, 5 slots old
//   OP                    forward the result 2 slots old
//   EX     tile_execute   forward the result 1 slot old; 16-to-1 mux per lane
//   WB                    the result, written into the state memory
//
//          tile_state     the state memory: 4 RAMs of 2**(AW - 2) rows, and the host's row port with
//                         its two register stages (P, T): a row read takes ROW_RD_LAT clocks
//          tile_ctrl      start, busy, done, error, the flip-flop bank, the cycle counter
//
// Forwarding covers distances MIN_DIST to 5 only (tile_read): a LUT that reads a row fewer than
// MIN_DIST slots after the LUT that writes it sets error instead.
//
// One clock per stage, one instruction per clock. Every RAM access has a stage of its own,
// followed by a stage that only registers the RAM's output (as an ASIC SRAM macro wants).
// N instructions keep the tile busy N + 9 clocks (start to done: N + 10).
//
// Signals between modules carry the name of the stage whose register drives them (if2_, dec2_,
// op_, ex_, wb_). tile_sva is bound to this module and reads them by those names.
module tile
  import tile_pkg::*;
#(
  parameter int                     LANES      = DEFAULT_LANES,
  parameter int                     PROG_DEPTH = DEFAULT_PROG_DEPTH,
  parameter int                     MIN_DIST   = DEFAULT_MIN_DIST,  // slots from a write to a read of it, 1 to 6
  parameter int                     TT_COPIES  = 4,         // copies of the truth-table register in EX
  parameter logic [TILE_N_BUGS-1:0] BUGS       = '0         // planted bugs, one bit each (tile_pkg)
) (
  input  logic                          clk,
  input  logic                          rst_n,

  input  logic [AW-1:0]                 cfg_ff_base,   // first flip-flop row (even, >= 8);
                                                       // set it at least one clock before start

  input  logic                          prog_we,
  input  logic [$clog2(PROG_DEPTH)-1:0] prog_addr,
  input  instr_t                        prog_wdata,

  input  logic                          row_we,
  input  logic                          row_re,
  input  row_t                          row_addr,
  input  logic [LANES-1:0]              row_wdata,
  output logic [LANES-1:0]              row_rdata,
  output logic                          row_rvalid,

  input  logic                          start,
  output logic                          busy,
  output logic                          done,
  output logic                          error,
  output logic [31:0]                   cycles
);

  if (MIN_DIST < 1 || MIN_DIST > FWD_REACH + 1) begin : g_bad_min_dist
    $fatal(1, "tile: MIN_DIST = %0d; it must be 1 to %0d (1: forward every distance, %0d: forward none)",
           MIN_DIST, FWD_REACH + 1, FWD_REACH + 1);
  end

  // AW (tile_pkg, the build's LANESIM_AW) is 10 to 12. LANESIM_AW_TRIAL, which only the
  // synthesis and place-and-route targets define, allows 13 and 14 to measure them.
  localparam int AW_MIN = 10;
`ifdef LANESIM_AW_TRIAL
  localparam int AW_MAX = 14;
`else
  localparam int AW_MAX = 12;
`endif
  if (AW < AW_MIN || AW > AW_MAX) begin : g_bad_aw
    $fatal(1, "tile: AW = %0d; it must be %0d to %0d", AW, AW_MIN, AW_MAX);
  end

  typedef logic [LANES-1:0] lanes_t;

  // tile_ctrl
  logic        bank;
  logic [31:0] cycles_next;

  // tile_fetch
  logic        fetching;
  logic        if1_valid;
  logic        if2_valid, if2_last, if2_lut, if2_edge, if2_known;
  instr_t      if2_ir;

  // tile_decode
  logic        dec1_valid, dec1_unknown;
  logic        dec2_valid, dec2_wr, dec2_edge, dec2_stop, dec2_bad_bank;
  logic [15:0] dec2_tt;
  phys_t       dec2_psrc [4];
  phys_t       dec2_pdst;
  logic [(1 << CMP_HI_W)-1:0] dec_gt_hi_tab, dec_eq_hi_tab;
  logic [(1 << CMP_LO_W)-1:0] dec_ge_lo_tab;

  // tile_state
  lanes_t      bk_rdata [N_BANKS];
  logic        row_t_host;

  // tile_read
  logic        rd1_valid, rd2_valid;
  logic        op_valid, op_wr, op_edge, op_stop;
  logic [15:0] op_tt;
  phys_t       op_dst;
  lanes_t      op_fwd [4];
  logic        op_hit1 [4];
  logic        wb_close;

  // tile_execute
  logic        ex_valid, ex_wr;
  phys_t       ex_dst;
  logic [15:0] ex_tt [TT_COPIES];
  logic        wb_valid, wb_wr, wb_edge, wb_stop;
  phys_t       wb_dst;
  lanes_t      wb_y;
  logic        wb1_wr;
  phys_t       wb1_dst;
  lanes_t      wb1_y, wb2_y;

  tile_ctrl u_ctrl (
    .clk          (clk),
    .rst_n        (rst_n),
    .start        (start),
    .busy         (busy),
    .done         (done),
    .error        (error),
    .cycles       (cycles),
    .bank         (bank),
    .dec1_unknown (dec1_unknown),
    .dec2_bad_bank(dec2_bad_bank),
    .wb_close     (wb_close),
    .wb_valid     (wb_valid),
    .wb_edge      (wb_edge),
    .wb_stop      (wb_stop),
    .cycles_next  (cycles_next)
  );

  tile_fetch #(.PROG_DEPTH(PROG_DEPTH)) u_fetch (
    .clk       (clk),
    .rst_n     (rst_n),
    .prog_we   (prog_we),
    .prog_addr (prog_addr),
    .prog_wdata(prog_wdata),
    .start     (start),
    .busy      (busy),
    .fetching  (fetching),
    .if1_valid (if1_valid),
    .if2_valid (if2_valid),
    .if2_last  (if2_last),
    .if2_ir    (if2_ir),
    .if2_lut   (if2_lut),
    .if2_edge  (if2_edge),
    .if2_known (if2_known)
  );

  tile_decode u_decode (
    .clk          (clk),
    .rst_n        (rst_n),
    .busy         (busy),
    .bank         (bank),
    .cfg_ff_base  (cfg_ff_base),
    .if2_valid    (if2_valid),
    .if2_last     (if2_last),
    .if2_ir       (if2_ir),
    .if2_lut      (if2_lut),
    .if2_edge     (if2_edge),
    .if2_known    (if2_known),
    .dec1_valid   (dec1_valid),
    .dec1_unknown (dec1_unknown),
    .dec2_valid   (dec2_valid),
    .dec2_wr      (dec2_wr),
    .dec2_edge    (dec2_edge),
    .dec2_stop    (dec2_stop),
    .dec2_bad_bank(dec2_bad_bank),
    .dec2_tt      (dec2_tt),
    .dec2_psrc    (dec2_psrc),
    .dec2_pdst    (dec2_pdst),
    .dec_gt_hi_tab(dec_gt_hi_tab),
    .dec_eq_hi_tab(dec_eq_hi_tab),
    .dec_ge_lo_tab(dec_ge_lo_tab)
  );

  tile_state #(.LANES(LANES), .BUGS(BUGS)) u_state (
    .clk          (clk),
    .rst_n        (rst_n),
    .busy         (busy),
    .bank         (bank),
    .dec_gt_hi_tab(dec_gt_hi_tab),
    .dec_eq_hi_tab(dec_eq_hi_tab),
    .dec_ge_lo_tab(dec_ge_lo_tab),
    .row_we       (row_we),
    .row_re       (row_re),
    .row_addr     (row_addr),
    .row_wdata    (row_wdata),
    .row_rdata    (row_rdata),
    .row_rvalid   (row_rvalid),
    .row_t_host   (row_t_host),
    .dec2_psrc    (dec2_psrc),
    .bk_rdata     (bk_rdata),
    .wb_valid     (wb_valid),
    .wb_wr        (wb_wr),
    .wb_dst       (wb_dst),
    .wb_y         (wb_y)
  );

  tile_read #(.LANES(LANES), .MIN_DIST(MIN_DIST), .BUGS(BUGS)) u_read (
    .clk       (clk),
    .rst_n     (rst_n),
    .dec2_valid(dec2_valid),
    .dec2_wr   (dec2_wr),
    .dec2_edge (dec2_edge),
    .dec2_stop (dec2_stop),
    .dec2_tt   (dec2_tt),
    .dec2_psrc (dec2_psrc),
    .dec2_pdst (dec2_pdst),
    .bk_rdata  (bk_rdata),
    .ex_valid  (ex_valid),
    .ex_wr     (ex_wr),
    .ex_dst    (ex_dst),
    .wb_valid  (wb_valid),
    .wb_wr     (wb_wr),
    .wb_dst    (wb_dst),
    .wb_y      (wb_y),
    .wb1_wr    (wb1_wr),
    .wb1_dst   (wb1_dst),
    .wb1_y     (wb1_y),
    .wb2_y     (wb2_y),
    .rd1_valid (rd1_valid),
    .rd2_valid (rd2_valid),
    .op_valid  (op_valid),
    .op_wr     (op_wr),
    .op_edge   (op_edge),
    .op_stop   (op_stop),
    .op_tt     (op_tt),
    .op_dst    (op_dst),
    .op_fwd    (op_fwd),
    .op_hit1   (op_hit1),
    .wb_close  (wb_close)
  );

  tile_execute #(.LANES(LANES), .TT_COPIES(TT_COPIES)) u_execute (
    .clk     (clk),
    .rst_n   (rst_n),
    .op_valid(op_valid),
    .op_wr   (op_wr),
    .op_edge (op_edge),
    .op_stop (op_stop),
    .op_tt   (op_tt),
    .op_dst  (op_dst),
    .op_fwd  (op_fwd),
    .op_hit1 (op_hit1),
    .ex_valid(ex_valid),
    .ex_wr   (ex_wr),
    .ex_dst  (ex_dst),
    .ex_tt   (ex_tt),
    .wb_valid(wb_valid),
    .wb_wr   (wb_wr),
    .wb_edge (wb_edge),
    .wb_stop (wb_stop),
    .wb_dst  (wb_dst),
    .wb_y    (wb_y),
    .wb1_wr  (wb1_wr),
    .wb1_dst (wb1_dst),
    .wb1_y   (wb1_y),
    .wb2_y   (wb2_y)
  );

endmodule
