// cpu_tests_pkg: the UVM tests for the cpu. uvm/README.md is the test plan.
//
//   test                 program                what it runs                          requirement
//   -------------------  ---------------------  ------------------------------------  -----------
//   cpu_smoke_test       cpu_smoke              sets value, ends in pass              the env works
package cpu_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import cpu_uvm_pkg::*;

  `include "uvm/cpu/tests/cpu_base_test.sv"
  `include "uvm/cpu/seq/cpu_smoke_vseq.sv"
  `include "uvm/cpu/tests/cpu_smoke_test.sv"

endpackage
