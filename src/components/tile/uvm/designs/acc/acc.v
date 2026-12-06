// A 4-bit accumulator: the first design LaneSim simulates.
//
// On each rising clock edge: rst clears sum; otherwise, if en is 1, sum becomes sum + in
// (mod 16). carry tells whether sum + in overflows 4 bits. Yosys turns this into
// 10 four-input LUTs and 4 flip-flops (src/components/compiler/README.md shows the compiled program).
module acc (
  input  wire       clk,
  input  wire       rst,     // synchronous reset
  input  wire       en,      // add only when enabled
  input  wire [3:0] in,
  output reg  [3:0] sum,
  output wire       carry    // 1 if sum + in overflows 4 bits
);
  wire [4:0] next = sum + in;   // 5 bits keep the carry
  assign carry = next[4];

  always @(posedge clk) begin
    if (rst)     sum <= 4'd0;
    else if (en) sum <= next[3:0];
  end
endmodule
