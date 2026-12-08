// tile_fetch: stages PC, IF1 and IF2. Reads one instruction per clock out of program memory.
//
//   PC     pc                          program RAM address
//   IF1    (program RAM array)         program RAM access
//   IF2    (program RAM output reg)    opcode decoded; EDGE or the last word stops the fetch
//
// Fetch starts at address 0 on `start` and runs until IF2 holds EDGE or the last word of program
// memory. The two instructions behind that one (in IF1 and at PC) are squashed (`kill`).
// The host writes program memory through the same RAM, only while the tile is idle.
module tile_fetch
  import tile_pkg::*;
#(
  parameter int PROG_DEPTH = DEFAULT_PROG_DEPTH
) (
  input  logic                          clk,
  input  logic                          rst_n,

  // host: program memory write port
  input  logic                          prog_we,
  input  logic [$clog2(PROG_DEPTH)-1:0] prog_addr,
  input  instr_t                        prog_wdata,

  input  logic                          start,
  input  logic                          busy,

  output logic                          fetching,
  output logic                          if1_valid,

  // IF2, to DEC1
  output logic                          if2_valid,
  output logic                          if2_last,      // the last word of program memory
  output instr_t                        if2_ir,
  output logic                          if2_lut,
  output logic                          if2_edge,
  output logic                          if2_known      // a defined opcode
);

  localparam int PAW = $clog2(PROG_DEPTH);

  logic [PAW-1:0] pc;
  logic           pc_last;                       // pc is the last word of program memory
  logic           if1_last;
  logic           kill;

  tile_sdp_ram #(.WIDTH(IW), .DEPTH(PROG_DEPTH), .OUT_REG(1'b1)) u_prog (
    .clk  (clk),
    .we   (prog_we && !busy),
    .waddr(prog_addr),
    .wdata(prog_wdata),
    .re   (fetching),
    .raddr(pc),
    .rdata(if2_ir)
  );

  assign if2_lut   = (if2_ir.op == OP_LUT);
  assign if2_edge  = (if2_ir.op == OP_EDGE);
  assign if2_known = if2_lut || if2_edge || (if2_ir.op == OP_NOP);
  // EDGE (or the last word of program memory) in IF2: stop fetching, squash IF1 and PC behind it
  assign kill      = if2_valid && (if2_edge || if2_last);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      fetching  <= 1'b0;
      pc        <= '0;
      pc_last   <= 1'b0;
      {if1_valid, if1_last, if2_valid, if2_last} <= '0;
    end else if (!busy && start) begin
      fetching  <= 1'b1;
      pc        <= '0;
      pc_last   <= (PROG_DEPTH == 1);
      if1_valid <= 1'b0;
      if2_valid <= 1'b0;
    end else begin
      if1_valid <= fetching && !kill;
      if1_last  <= pc_last;
      if2_valid <= if1_valid && !kill;
      if2_last  <= if1_last;
      if (fetching) begin
        if (pc_last) fetching <= 1'b0;
        else begin
          pc      <= pc + 1'b1;
          pc_last <= (pc == PAW'(PROG_DEPTH - 2));
        end
      end
      if (kill) fetching <= 1'b0;
    end
  end

endmodule
