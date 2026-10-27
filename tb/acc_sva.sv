// acc_sva: assertions on the accumulator, bound into every copy of `acc` in the reference lanes.
//
// These are the design's rules written as SVA. They run in the normal simulator, on the 64
// reference copies, and say which lane broke a rule (the instance path names the lane). The same
// rules also run on the tile, compiled into logic, as the fail* outputs of acc_checked.v.
module acc_sva
  import uvm_pkg::*;
(
  input wire       clk,
  input wire       rst,
  input wire       en,
  input wire [3:0] in,
  input wire [3:0] sum,
  input wire       carry
);
  `include "uvm_macros.svh"

  // Check only after the first reset: before it, sum is X in a 4-state simulator.
  bit started = 1'b0;
  always @(posedge clk) if (rst) started <= 1'b1;

  default clocking cb @(posedge clk); endclocking
  default disable iff (!started);

  a_reset_clears_sum: assert property (rst |=> sum == 4'd0)
    else `uvm_error("ACC_SVA", $sformatf("%m: sum is %0d one cycle after rst, should be 0", sum))
  a_enabled_cycle_adds: assert property (!rst && en |=> sum == 4'($past(sum) + $past(in)))
    else `uvm_error("ACC_SVA", $sformatf("%m: sum is %0d after adding, should be %0d",
                                          sum, 4'($past(sum) + $past(in))))
  a_disabled_cycle_holds: assert property (!rst && !en |=> sum == $past(sum))
    else `uvm_error("ACC_SVA", $sformatf("%m: sum changed from %0d to %0d with en = 0", $past(sum), sum))
  a_carry_is_bit_4: assert property (carry == ({1'b0, sum} + {1'b0, in} > 5'd15))
    else `uvm_error("ACC_SVA", $sformatf("%m: carry is %0b for %0d + %0d", carry, sum, in))

  c_overflow:             cover property (!rst && en && carry);
  c_reset_while_disabled: cover property (rst && !en);
  c_wraps_to_zero:        cover property (!rst && en ##1 sum == 4'd0);
endmodule

bind acc acc_sva u_acc_sva (.*);
