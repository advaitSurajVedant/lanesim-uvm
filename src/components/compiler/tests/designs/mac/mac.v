// A multiply-accumulate: acc <= acc + a * b every enabled cycle, clr empties it.
//
// The opposite of the accumulator for a pipelined tile: a multiplier is deep (many levels of
// LUTs, each needing the one before) and narrow at the bottom, so results are read soon after
// they are written. WIDTH sets the operand size; ACC_W the accumulator.
module mac #(
  parameter int WIDTH = 8,
  parameter int ACC_W = 20
) (
  input  wire               clk,
  input  wire               clr,     // synchronous: empty the accumulator
  input  wire               en,      // add a * b this cycle
  input  wire [WIDTH-1:0]   a,
  input  wire [WIDTH-1:0]   b,
  output reg  [ACC_W-1:0]   acc
);
  wire [2*WIDTH-1:0] p = a * b;
  always @(posedge clk) begin
    if (clr)     acc <= '0;
    else if (en) acc <= acc + ACC_W'(p);
  end
endmodule
