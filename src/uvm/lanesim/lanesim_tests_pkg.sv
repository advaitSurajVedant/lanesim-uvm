// lanesim_tests_pkg: the sequences and tests of the machine (src/uvm/README.md, Machine).
package lanesim_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import lanesim_uvm_pkg::*;
  import tile_pkg::IW, tile_pkg::RW;

  `include "uvm/lanesim/seq/lanesim_tests_vseqs.sv"
  `include "uvm/lanesim/tests/lanesim_base_test.sv"
  `include "uvm/lanesim/tests/ls_tests.sv"
endpackage
