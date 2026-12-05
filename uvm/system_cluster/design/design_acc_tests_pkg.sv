// design_acc_tests_pkg: the accumulator's lane tests, coverage and UVM tests (tile/uvm/design/),
// compiled unchanged against the cluster's design-level environment.
package design_acc_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import cluster_map_pkg::*;
  import design_uvm_pkg::*;

  `include "../tile/uvm/design/seq/acc_stim.sv"
  `include "../tile/uvm/design/seq/acc_random_stim.sv"
  `include "../tile/uvm/design/seq/acc_overflow_stim.sv"
  `include "../tile/uvm/design/seq/acc_hold_stim.sv"
  `include "../tile/uvm/design/seq/acc_reset_stim.sv"
  `include "../tile/uvm/design/seq/acc_count_stim.sv"
  `include "../tile/uvm/design/seq/acc_walk_stim.sv"
  `include "../tile/uvm/design/seq/acc_max_stim.sv"
  `include "../tile/uvm/design/seq/acc_idle_stim.sv"
  `include "../tile/uvm/design/env/acc_coverage.sv"
  `include "../tile/uvm/design/tests/acc_base_test.sv"
  `include "../tile/uvm/design/tests/acc_smoke_test.sv"
  `include "../tile/uvm/design/tests/acc_random_test.sv"
  `include "../tile/uvm/design/tests/acc_mixed_test.sv"
  `include "../tile/uvm/design/tests/acc_corner_test.sv"
  `include "../tile/uvm/design/tests/acc_reset_test.sv"

endpackage
