// acc with three checks built in, so the checks run on the tile in every lane.
//
// SystemVerilog assertions can't be compiled to LUTs, but the same rules written as plain logic
// can. Each fail bit is 1 in exactly the lanes (tests) where a rule broke in that cycle, so the
// host learns which of the 64 tests failed and when. Outputs named fail* are treated as checks
// by the testbench: any 1 is reported as an error.
//
//   fail[0]  reset:  one cycle after rst = 1, sum must be 0
//   fail[1]  hold:   one cycle after rst = 0 and en = 0, sum must be unchanged
//   fail[2]  add:    one cycle after rst = 0 and en = 1, sum must be old sum + old in (mod 16)
module acc_checked (
  input  wire       clk,
  input  wire       rst,
  input  wire       en,
  input  wire [3:0] in,
  output wire [3:0] sum,
  output wire       carry,
  output wire [2:0] fail
);
  acc dut (.clk(clk), .rst(rst), .en(en), .in(in), .sum(sum), .carry(carry));

  // What happened last cycle. valid stays 0 until the first clock edge has happened.
  reg       valid   = 1'b0;
  reg       was_rst = 1'b0;
  reg       was_en  = 1'b0;
  reg [3:0] old_sum = 4'd0;
  reg [3:0] old_in  = 4'd0;
  always @(posedge clk) begin
    valid   <= 1'b1;
    was_rst <= rst;
    was_en  <= en;
    old_sum <= sum;
    old_in  <= in;
  end

  wire [3:0] expected_add = old_sum + old_in;

  assign fail[0] = valid &&  was_rst            && (sum != 4'd0);
  assign fail[1] = valid && !was_rst && !was_en && (sum != old_sum);
  assign fail[2] = valid && !was_rst &&  was_en && (sum != expected_add);
endmodule
