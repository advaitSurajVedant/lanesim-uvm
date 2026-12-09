// mac12x6: 6 copies of mac12 (mac with 12-bit operands and a 28-bit sum) side by side, sharing
// only clk, clr and en. Copy i takes a[12i+11:12i] and b[12i+11:12i] and drives acc[28i+27:28i].
// What many_v(6) in scale.py writes, as a file: a design that fills 2 tiles of 4,096 rows (AW 12),
// which the machine's tests run (src/uvm/README.md).
module mac12x6 (input wire clk, input wire clr, input wire en,
  input wire [71:0] a, input wire [71:0] b,
  output wire [167:0] acc);
  mac #(.WIDTH(12), .ACC_W(28)) u0 (.clk(clk), .clr(clr), .en(en), .a(a[11:0]), .b(b[11:0]), .acc(acc[27:0]));
  mac #(.WIDTH(12), .ACC_W(28)) u1 (.clk(clk), .clr(clr), .en(en), .a(a[23:12]), .b(b[23:12]), .acc(acc[55:28]));
  mac #(.WIDTH(12), .ACC_W(28)) u2 (.clk(clk), .clr(clr), .en(en), .a(a[35:24]), .b(b[35:24]), .acc(acc[83:56]));
  mac #(.WIDTH(12), .ACC_W(28)) u3 (.clk(clk), .clr(clr), .en(en), .a(a[47:36]), .b(b[47:36]), .acc(acc[111:84]));
  mac #(.WIDTH(12), .ACC_W(28)) u4 (.clk(clk), .clr(clr), .en(en), .a(a[59:48]), .b(b[59:48]), .acc(acc[139:112]));
  mac #(.WIDTH(12), .ACC_W(28)) u5 (.clk(clk), .clr(clr), .en(en), .a(a[71:60]), .b(b[71:60]), .acc(acc[167:140]));
endmodule
