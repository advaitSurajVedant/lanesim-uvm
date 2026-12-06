// A packed array of two dimensions: Yosys names its bits m[0] to m[7], which are not one bit in
// the RTL. tests/test_flops.py checks that a testbench build of ref_lanes.sv stops with the name.
module packed2d (
  input  wire       clk,
  input  wire [3:0] a,
  input  wire [3:0] b,
  output wire       y
);
  logic [1:0][3:0] m;
  always @(posedge clk) m <= {a, b ^ 4'b0101};
  assign y = ^m;
endmodule
