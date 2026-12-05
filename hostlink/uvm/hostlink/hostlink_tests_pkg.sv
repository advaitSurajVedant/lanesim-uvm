// hostlink_tests_pkg: the UVM tests for the hostlink. uvm/README.md is the test plan.
//
//   test                        what it runs                                       requirement
//   --------------------------  -------------------------------------------------  -----------
//   hostlink_smoke_test         each command a few times, by hand                  the env works
//
package hostlink_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import hostlink_pkg::*;
  import hostlink_uvm_pkg::*;

  `include "uvm/hostlink/tests/hostlink_base_test.sv"
  `include "uvm/hostlink/seq/hostlink_smoke_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_smoke_test.sv"

endpackage
