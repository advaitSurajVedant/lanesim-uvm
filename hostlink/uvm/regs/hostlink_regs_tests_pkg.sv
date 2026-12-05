// hostlink_regs_tests_pkg: the UVM tests of the register front-end level. uvm/README.md
// (Register front-end level) is the test plan.
//
//   test                         what it runs                                        requirement
//   ---------------------------  --------------------------------------------------  -----------
//   hostlink_regs_smoke_test     each command by hand, each result read back         R1, R2
//
//   Every test checks R1 to R4 through the scoreboard and sva/hostlink_regs_sva.sv.
package hostlink_regs_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import hostlink_pkg::*;
  import hostlink_uvm_pkg::*;
  import hostlink_tests_pkg::*;
  import hostlink_regs_uvm_pkg::*;

  `include "uvm/regs/tests/hostlink_regs_base_test.sv"
  `include "uvm/regs/seq/hostlink_regs_smoke_vseq.sv"
  `include "uvm/regs/tests/hostlink_regs_smoke_test.sv"

endpackage
