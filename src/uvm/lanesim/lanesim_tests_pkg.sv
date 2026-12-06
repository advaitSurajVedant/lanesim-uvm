// lanesim_tests_pkg: the sequences and tests of the pin level (src/uvm/README.md, Machine).
package lanesim_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import lanesim_uvm_pkg::*;

  `include "uvm/lanesim/seq/lanesim_run_vseq.sv"
  `include "uvm/lanesim/seq/lanesim_again_vseq.sv"
  `include "uvm/lanesim/seq/lanesim_image_vseq.sv"
  `include "uvm/lanesim/seq/lanesim_design_bug_vseq.sv"

  `include "uvm/lanesim/tests/lanesim_base_test.sv"
  `include "uvm/lanesim/tests/ls_smoke_test.sv"
  `include "uvm/lanesim/tests/ls_run_test.sv"
  `include "uvm/lanesim/tests/ls_again_test.sv"
  `include "uvm/lanesim/tests/ls_image_test.sv"
  `include "uvm/lanesim/tests/ls_design_bug_test.sv"
endpackage
