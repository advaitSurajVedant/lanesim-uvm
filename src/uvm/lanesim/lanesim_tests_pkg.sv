// lanesim_tests_pkg: the sequences and tests of the machine (src/uvm/README.md, Machine).
package lanesim_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import lanesim_uvm_pkg::*;
  import tile_pkg::IW, tile_pkg::RW;
  import system_pkg::SZ_TILES, system_pkg::SZ_TILES_W, system_pkg::SZ_AW, system_pkg::SZ_AW_W;
  import system_pkg::SZ_PROG, system_pkg::SZ_XCHG, system_pkg::SZ_LOG_W;

  `include "uvm/lanesim/seq/lanesim_tests_vseqs.sv"
  `include "uvm/lanesim/tests/lanesim_base_test.sv"
  `include "uvm/lanesim/tests/ls_tests.sv"
endpackage
