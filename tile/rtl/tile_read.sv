// tile_read: stages RD1, RD2 and OP. Collects the 4 operands of a LUT: the rows read from the
// state memory, or a result still on its way there. Checks that no LUT reads a row too soon.
//
//   RD1    state memory array access; row compares for RD2
//   RD2    state memory output; forward results 3, 4 or 5 slots old; row compare for OP
//   OP     forward the result 2 slots old; row compare for EX
//
// A LUT writes its row at the end of WB, 9 clocks after issue; one issued d slots later has its
// read address taken at the end of DEC2, d + 4 clocks after the writer issued. So the state
// memory has the result only for d >= 6. For d = 1..5 the result is still in the pipeline. One
// row compare per distance and source finds it, done one stage early and registered:
//
//   d   reader in   result taken from   compared in (writer then in)
//   1   EX          wb_y                OP  (EX)                       <- mux in tile_execute
//   2   OP          wb_y                RD2 (EX)
//   3   RD2         wb_y                RD1 (EX)
//   4   RD2         wb1_y               RD1 (WB)
//   5   RD2         wb2_y               RD1 (one behind WB)
//
// MIN_DIST decides what each compare does. For d >= MIN_DIST it selects a forwarding mux. Each
// stage overrides what the stage before chose, and later stages see younger writers, so the
// youngest write wins without a priority encoder. For d < MIN_DIST there is no mux: the program
// broke the read-after-write rule. The hit is registered, ORed with the other distances behind
// the reader (gated by the reader being a LUT) and leaves as wb_close when the reader is in WB;
// tile_ctrl sets error. The registers that carry it through EX and WB are here, beside the
// compares that feed them.
//
// BUGS can remove the distance-4 path, the distance-5 path or the check (tile_pkg), so a
// testbench can check that it notices each one.
module tile_read
  import tile_pkg::*;
#(
  parameter int                     LANES    = DEFAULT_LANES,
  parameter int                     MIN_DIST = DEFAULT_MIN_DIST,
  parameter logic [TILE_N_BUGS-1:0] BUGS     = '0
) (
  input  logic             clk,
  input  logic             rst_n,

  // from DEC2
  input  logic             dec2_valid,
  input  logic             dec2_wr,
  input  logic             dec2_edge,
  input  logic             dec2_stop,
  input  logic [15:0]      dec2_tt,
  input  phys_t            dec2_psrc [4],
  input  phys_t            dec2_pdst,

  // state memory output: source k from memory bank k, valid in RD2
  input  logic [LANES-1:0] bk_rdata [N_BANKS],

  // the instructions ahead and their results, for forwarding
  input  logic             ex_valid,
  input  logic             ex_wr,
  input  phys_t            ex_dst,
  input  logic             wb_valid,
  input  logic             wb_wr,
  input  phys_t            wb_dst,
  input  logic [LANES-1:0] wb_y,
  input  logic             wb1_wr,
  input  phys_t            wb1_dst,
  input  logic [LANES-1:0] wb1_y,
  input  logic [LANES-1:0] wb2_y,

  output logic             rd1_valid,
  output logic             rd2_valid,

  // OP, to EX
  output logic             op_valid,
  output logic             op_wr,
  output logic             op_edge,
  output logic             op_stop,
  output logic [15:0]      op_tt,
  output phys_t            op_dst,
  output logic [LANES-1:0] op_fwd [4],        // the operands, after OP's forwarding
  output logic             op_hit1 [4],       // source k is the row EX is about to compute (d = 1)

  // the instruction in WB read a row fewer than MIN_DIST slots after it was written
  output logic             wb_close
);

  // Bit d-1 of each mask is distance d: forwarded (FWD) or checked (CHK).
  function automatic logic [4:0] fwd_paths();
    logic [4:0] m;
    for (int d = 1; d <= FWD_REACH; d++) m[d-1] = (d >= MIN_DIST);
    if (BUGS[TILE_BUG_NO_FWD4]) m[3] = 1'b0;
    if (BUGS[TILE_BUG_NO_FWD5]) m[4] = 1'b0;
    return m;
  endfunction

  function automatic logic [4:0] chk_paths();
    logic [4:0] m;
    for (int d = 1; d <= FWD_REACH; d++) m[d-1] = (d < MIN_DIST) && !BUGS[TILE_BUG_NO_CHECK];
    return m;
  endfunction

  localparam logic [4:0] FWD = fwd_paths();
  localparam logic [4:0] CHK = chk_paths();

  typedef logic [LANES-1:0] lanes_t;

  logic        rd1_wr, rd1_edge, rd1_stop;
  logic [15:0] rd1_tt;
  phys_t       rd1_src [4];
  phys_t       rd1_dst;
  logic [2:0]  rd1_hit [4];

  logic        rd2_wr, rd2_edge, rd2_stop;
  logic [15:0] rd2_tt;
  phys_t       rd2_src [4];
  phys_t       rd2_dst;
  logic [2:0]  rd2_hit [4];                      // source k matches wb / wb1 / wb2 (d = 3, 4, 5)
  logic        rd2_hit2 [4];
  lanes_t      rd2_fwd [4];                      // state memory output, or wb / wb1 / wb2

  phys_t       op_src [4];
  lanes_t      op_opnd [4];
  logic        op_hit [4];                       // source k matches wb (d = 2)

  // the row compares, before the masks
  logic [2:0]  rd1_cmp [4];                      // source k matches ex / wb / wb1 (d = 3, 4, 5)
  logic        rd2_cmp2 [4];
  logic        op_cmp1 [4];

  // the check: hits registered by distance, then combined behind the reader
  logic [2:0]  rd1_close [4];
  logic        rd2_close2 [4];
  logic        op_close1 [4];
  logic [2:0]  rd2_close [4];                    // d = 3, 4, 5
  logic        op_close2 [4];
  logic        op_close345;
  logic        ex_close1 [4];
  logic        ex_close2345;
  logic        any_rd2, any_op, any_ex;

  always_comb begin
    for (int k = 0; k < 4; k++) begin
      // compares, one stage ahead of the mux or the check they feed
      rd1_cmp[k][0] = ex_valid && ex_wr && ex_dst  == rd1_src[k];   // d = 3
      rd1_cmp[k][1] = wb_valid && wb_wr && wb_dst  == rd1_src[k];   // d = 4
      rd1_cmp[k][2] = wb1_wr            && wb1_dst == rd1_src[k];   // d = 5
      rd2_cmp2[k]   = ex_valid && ex_wr && ex_dst  == rd2_src[k];   // d = 2
      op_cmp1[k]    = ex_valid && ex_wr && ex_dst  == op_src[k];    // d = 1

      rd1_hit[k]    = rd1_cmp[k] & FWD[4:2];
      rd2_hit2[k]   = rd2_cmp2[k] && FWD[1];
      op_hit1[k]    = op_cmp1[k]  && FWD[0];
      rd1_close[k]  = rd1_cmp[k] & CHK[4:2];
      rd2_close2[k] = rd2_cmp2[k] && CHK[1];
      op_close1[k]  = op_cmp1[k]  && CHK[0];

      // RD2: the youngest of wb, wb1, wb2 that matches, else the state memory
      if      (rd2_hit[k][0]) rd2_fwd[k] = wb_y;
      else if (rd2_hit[k][1]) rd2_fwd[k] = wb1_y;
      else if (rd2_hit[k][2]) rd2_fwd[k] = wb2_y;
      else                    rd2_fwd[k] = bk_rdata[k];
      // OP: one 2:1 mux
      op_fwd[k] = op_hit[k] ? wb_y : op_opnd[k];
    end

    // the check's registered hits, ORed over the 4 sources
    any_rd2 = 1'b0;
    any_op  = 1'b0;
    any_ex  = 1'b0;
    for (int k = 0; k < 4; k++) begin
      any_rd2 |= |rd2_close[k];
      any_op  |= op_close2[k];
      any_ex  |= ex_close1[k];
    end
  end

  // Datapath registers (no reset: they only matter when the matching valid bit is set)
  always_ff @(posedge clk) begin
    rd1_tt   <= dec2_tt;
    rd1_src  <= dec2_psrc;
    rd1_dst  <= dec2_pdst;

    rd2_tt   <= rd1_tt;
    rd2_src  <= rd1_src;
    rd2_dst  <= rd1_dst;
    rd2_hit  <= rd1_hit;

    op_tt    <= rd2_tt;
    op_src   <= rd2_src;
    op_dst   <= rd2_dst;
    op_opnd  <= rd2_fwd;
    op_hit   <= rd2_hit2;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      {rd1_valid, rd1_wr, rd1_edge, rd1_stop} <= '0;
      {rd2_valid, rd2_wr, rd2_edge, rd2_stop} <= '0;
      {op_valid,  op_wr,  op_edge,  op_stop}  <= '0;
    end else begin
      {rd1_valid, rd1_wr, rd1_edge, rd1_stop} <= {dec2_valid, dec2_wr, dec2_edge, dec2_stop};
      {rd2_valid, rd2_wr, rd2_edge, rd2_stop} <= {rd1_valid,  rd1_wr,  rd1_edge,  rd1_stop};
      {op_valid,  op_wr,  op_edge,  op_stop}  <= {rd2_valid,  rd2_wr,  rd2_edge,  rd2_stop};
    end
  end

  // The check. Only a LUT reads its sources (wr: a valid LUT), so the hits count only while the
  // reader is one; a NOP, EDGE or an empty slot never sets error.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rd2_close    <= '{default: '0};
      op_close2    <= '{default: 1'b0};
      op_close345  <= 1'b0;
      ex_close1    <= '{default: 1'b0};
      ex_close2345 <= 1'b0;
      wb_close     <= 1'b0;
    end else begin
      rd2_close    <= rd1_close;
      op_close2    <= rd2_close2;
      op_close345  <= rd2_wr && any_rd2;
      ex_close1    <= op_close1;
      ex_close2345 <= op_close345 || (op_wr && any_op);
      wb_close     <= ex_close2345 || (ex_wr && any_ex);
    end
  end

endmodule
