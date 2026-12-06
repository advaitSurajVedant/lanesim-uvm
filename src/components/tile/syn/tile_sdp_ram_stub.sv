// A stand-in for tile_sdp_ram, for counting logic levels only (tools/depth.py, `make depth`).
// Not a RAM, and never simulated.
//
// An SRAM macro registers its address and data at the clock edge and its array drives the output
// some time later (its access time). Here the inputs go into registers (so a path into the RAM
// ends there) and the output comes out of a register named sram_array_q, which depth.py treats as
// "the SRAM's access time": a path starting there is reported as SRAM + n levels. With OUT_REG the
// output passes one more, ordinary register (the macro's output register), as in the real RAM.
module tile_sdp_ram #(
  parameter int WIDTH   = 64,
  parameter int DEPTH   = 1024,
  parameter bit OUT_REG = 1'b1
) (
  input  logic                     clk,
  input  logic                     we,
  input  logic [$clog2(DEPTH)-1:0] waddr,
  input  logic [WIDTH-1:0]         wdata,
  input  logic                     re,
  input  logic [$clog2(DEPTH)-1:0] raddr,
  output logic [WIDTH-1:0]         rdata
);
  localparam int A = $clog2(DEPTH);
  (* keep *) logic             in_we, in_re;
  (* keep *) logic [A-1:0]     in_waddr, in_raddr;
  (* keep *) logic [WIDTH-1:0] in_wdata;
  (* keep *) logic [WIDTH-1:0] sram_array_q;
  always_ff @(posedge clk) begin
    in_we <= we; in_re <= re; in_waddr <= waddr; in_raddr <= raddr; in_wdata <= wdata;
  end
  // any function of the captured inputs will do; this one is one gate deep
  always_ff @(posedge clk)
    for (int i = 0; i < WIDTH; i++)
      sram_array_q[i] <= in_wdata[i] ^ in_raddr[i % A] ^ in_waddr[i % A] ^ in_we ^ in_re;
  if (OUT_REG) begin : g_oreg
    always_ff @(posedge clk) rdata <= sram_array_q;
  end else begin : g_noreg
    assign rdata = sram_array_q;
  end
endmodule
