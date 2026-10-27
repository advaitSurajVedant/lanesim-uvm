// A deliberately broken accumulator, for checking that the tests catch bugs.
//
// BUG: reset sits inside the enable, so rst only clears sum when en is also 1.
// Tests that never reset with en = 0 still pass; tests that do should fail, and the
// failures should appear only in the lanes whose stimulus hit that case.
module acc (
  input  wire       clk,
  input  wire       rst,
  input  wire       en,
  input  wire [3:0] in,
  output reg  [3:0] sum,
  output wire       carry
);
  wire [4:0] next = sum + in;
  assign carry = next[4];

  always @(posedge clk) begin
    if (en) begin
      if (rst) sum <= 4'd0;
      else     sum <= next[3:0];
    end
  end
endmodule
