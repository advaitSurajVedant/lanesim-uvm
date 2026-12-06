// Flip-flops whose names the compiler must turn back into RTL names: a descending range that
// does not start at 0 (Yosys numbers its bits from 0), an ascending range, and a register with a
// starting value inside a submodule (a dotted name). tests/test_flops.py compiles it.
module ranges_sub (
  input  wire clk,
  input  wire d,
  output wire y
);
  reg [1:0] hist = 2'b10;
  always @(posedge clk) hist <= {hist[0], d};
  assign y = ^hist;
endmodule

module ranges (
  input  wire       clk,
  input  wire [3:0] a,
  input  wire [3:0] b,
  output wire [2:0] y
);
  reg [7:4] r;
  reg [0:3] u;
  ranges_sub u_sub (.clk(clk), .d(a[0] ^ b[3]), .y(y[2]));
  always @(posedge clk) begin
    r <= a + b;
    u <= a ^ {b[2:0], b[3]};
  end
  assign y[0] = ^r;
  assign y[1] = ^(u & r);
endmodule
