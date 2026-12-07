// mac12: mac with 12-bit operands and a 28-bit sum, a compiler test design of about half a tile
// (463 LUTs, 464 instructions). Its multiplier is deep and narrow, so it shows the NOPs a
// read-after-write rule costs.
module mac12 (input wire clk, input wire clr, input wire en, input wire [11:0] a, input wire [11:0] b, output wire [27:0] acc);
  mac #(.WIDTH(12), .ACC_W(28)) u_mac (.clk(clk), .clr(clr), .en(en), .a(a), .b(b), .acc(acc));
endmodule
