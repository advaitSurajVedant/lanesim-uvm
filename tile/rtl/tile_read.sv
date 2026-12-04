// tile_read: stages RD1, RD2 and OP. Collects the 4 operands of a LUT: the rows read from the
// state memory, or a result still on its way there.
//
//   RD1    state memory array access; compares for the forwarding done in RD2
//   RD2    state memory output; forward results 3, 4 or 5 slots old
//   OP     forward the result 2 slots old
//
// Forwarding. A LUT writes its row at the end of WB, 9 clocks after issue; one issued d slots
// later has its read address taken at the end of DEC2, d + 4 clocks after the writer issued. So
// the state memory has the result only for d >= 6. For d = 1..5 the result is picked up on the
// way: the reader's operand passes RD2, OP and EX, and in each of those stages the writer is in
// WB or just behind it. Each stage overrides what the stage before chose, and later stages see
// younger writers, so the youngest write wins without a priority encoder. Every row compare is
// done one stage early and registered, so a forwarding mux has a registered select:
//
//   d   reader in   result taken from   compared in (writer then in)
//   1   EX          wb_y                OP  (EX)                       <- mux in tile_execute
//   2   OP          wb_y                RD2 (EX)
//   3   RD2         wb_y                RD1 (EX)
//   4   RD2         wb1_y               RD1 (WB)
//   5   RD2         wb2_y               RD1 (one behind WB)
//
// FWD has one bit per path (bit d-1: results d slots old), so a testbench can remove each path
// on its own and check that it notices.
module tile_read
  import tile_pkg::*;
#(
  parameter int         LANES = DEFAULT_LANES,
  parameter logic [4:0] FWD   = 5'b11111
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
  output logic             op_hit1 [4]        // source k is the row EX is about to compute (d = 1)
);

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

  always_comb begin
    for (int k = 0; k < 4; k++) begin
      // compares, one stage ahead of the mux they select
      rd1_hit[k][0] = FWD[2] && ex_valid && ex_wr && ex_dst  == rd1_src[k];   // d = 3
      rd1_hit[k][1] = FWD[3] && wb_valid && wb_wr && wb_dst  == rd1_src[k];   // d = 4
      rd1_hit[k][2] = FWD[4] && wb1_wr            && wb1_dst == rd1_src[k];   // d = 5
      rd2_hit2[k]   = FWD[1] && ex_valid && ex_wr && ex_dst  == rd2_src[k];   // d = 2
      op_hit1[k]    = FWD[0] && ex_valid && ex_wr && ex_dst  == op_src[k];    // d = 1

      // RD2: the youngest of wb, wb1, wb2 that matches, else the state memory
      if      (rd2_hit[k][0]) rd2_fwd[k] = wb_y;
      else if (rd2_hit[k][1]) rd2_fwd[k] = wb1_y;
      else if (rd2_hit[k][2]) rd2_fwd[k] = wb2_y;
      else                    rd2_fwd[k] = bk_rdata[k];
      // OP: one 2:1 mux
      op_fwd[k] = op_hit[k] ? wb_y : op_opnd[k];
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

endmodule
