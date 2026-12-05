// tile_execute: stages EX and WB. Evaluates the LUT in every lane and holds the result for the
// state memory's write port.
//
//   EX     forward the result 1 slot old; 16-to-1 mux per lane, selected by the 4 operands
//   WB     the result (wb_y) and its row (wb_dst); tile_state writes it
//
// The only path from one instruction's result to the next one's is
// wb_y -> 2:1 mux -> 16:1 mux -> wb_y, all inside this module. It is the shortest loop a
// pipeline with this instruction set can have: the stages in front of EX cost nothing per
// instruction, only clocks at the end of a run.
//
// wb1 and wb2 are the two results before the one in WB, kept for tile_read's forwarding.
module tile_execute
  import tile_pkg::*;
#(
  parameter int LANES     = DEFAULT_LANES,
  parameter int TT_COPIES = 4
) (
  input  logic             clk,
  input  logic             rst_n,

  // from OP
  input  logic             op_valid,
  input  logic             op_wr,
  input  logic             op_edge,
  input  logic             op_stop,
  input  logic [15:0]      op_tt,
  input  phys_t            op_dst,
  input  logic [LANES-1:0] op_fwd [4],
  input  logic             op_hit1 [4],

  // EX
  output logic             ex_valid,
  output logic             ex_wr,
  output phys_t            ex_dst,
  output logic [15:0]      ex_tt [TT_COPIES],

  // WB
  output logic             wb_valid,
  output logic             wb_wr,
  output logic             wb_edge,
  output logic             wb_stop,
  output phys_t            wb_dst,
  output logic [LANES-1:0] wb_y,

  // the two results before the one in WB
  output logic             wb1_wr,
  output phys_t            wb1_dst,
  output logic [LANES-1:0] wb1_y,
  output logic [LANES-1:0] wb2_y
);

  localparam int GROUP = LANES / TT_COPIES;

  typedef logic [LANES-1:0] lanes_t;

  logic   ex_edge, ex_stop;
  lanes_t ex_opnd [4];
  logic   ex_hit [4];                            // source k matches wb (d = 1)
  lanes_t opnd [4];
  lanes_t y;

  always_comb begin
    for (int k = 0; k < 4; k++)
      opnd[k] = ex_hit[k] ? wb_y : ex_opnd[k];
    for (int i = 0; i < LANES; i++)
      y[i] = ex_tt[i / GROUP][{opnd[3][i], opnd[2][i], opnd[1][i], opnd[0][i]}];
  end

  // The truth table into EX as TT_COPIES registers, kept apart in synthesis: each copy drives
  // LANES / TT_COPIES lanes, so no one register fans out to all the 16-to-1 muxes.
  for (genvar c = 0; c < TT_COPIES; c++) begin : g_tt
    (* keep = "true", dont_touch = "true", equivalent_register_removal = "no" *) logic [15:0] q;
    always_ff @(posedge clk) q <= op_tt;
    assign ex_tt[c] = q;
  end

  // Datapath registers (no reset: they only matter when the matching valid bit is set)
  always_ff @(posedge clk) begin
    ex_dst   <= op_dst;
    ex_opnd  <= op_fwd;
    ex_hit   <= op_hit1;

    wb_dst   <= ex_dst;
    wb_y     <= y;
    wb1_dst  <= wb_dst;
    wb1_y    <= wb_y;
    wb2_y    <= wb1_y;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      {ex_valid, ex_wr, ex_edge, ex_stop} <= '0;
      {wb_valid, wb_wr, wb_edge, wb_stop} <= '0;
      wb1_wr <= 1'b0;
    end else begin
      {ex_valid, ex_wr, ex_edge, ex_stop} <= {op_valid, op_wr, op_edge, op_stop};
      {wb_valid, wb_wr, wb_edge, wb_stop} <= {ex_valid, ex_wr, ex_edge, ex_stop};
      wb1_wr <= wb_valid && wb_wr;
    end
  end

endmodule
