// acc_tests_pkg: stimulus, coverage and tests for the accumulator (bench/designs/acc).
//
// A "lane test" is a stimulus pattern for one lane. A UVM test fills all 64 lanes with lane
// tests, so one run of the tile is a batch of 64 tests. acc_mixed_test runs 8 different lane
// tests on 8 lanes each.
package acc_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import design_map_pkg::*;
  import lanes_uvm_pkg::*;

  `include "uvm/design/seq/acc_stim.sv"
  `include "uvm/design/seq/acc_random_stim.sv"
  `include "uvm/design/seq/acc_overflow_stim.sv"
  `include "uvm/design/seq/acc_hold_stim.sv"
  `include "uvm/design/seq/acc_reset_stim.sv"
  `include "uvm/design/seq/acc_count_stim.sv"
  `include "uvm/design/seq/acc_walk_stim.sv"
  `include "uvm/design/seq/acc_max_stim.sv"
  `include "uvm/design/seq/acc_idle_stim.sv"
  `include "uvm/design/env/acc_coverage.sv"
  `include "uvm/design/tests/acc_base_test.sv"
  `include "uvm/design/tests/acc_smoke_test.sv"
  `include "uvm/design/tests/acc_random_test.sv"
  `include "uvm/design/tests/acc_mixed_test.sv"
  `include "uvm/design/tests/acc_corner_test.sv"
  `include "uvm/design/tests/acc_reset_test.sv"

endpackage
