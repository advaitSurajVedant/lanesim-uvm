// rows_tests_pkg: the row-level UVM tests for the cluster. uvm/README.md is the test plan.
//
//   test               what it runs                                         for
//   -----------------  ---------------------------------------------------  ---------------------
//   rows_smoke_test    short programs, a table of 4 entries, 3 runs         the environment works
//   rows_random_test   random programs and tables of 0 to 200 entries      C1, C4, C6, C8
//   rows_host_test     every row of every tile, tiles taking turns          C2
//   rows_length_test   each tile in turn ends last; all equal               C3
//   rows_xchg_test     tables of 0, 1, 300, 700, XCHG_DEPTH entries         C4
//   rows_stall_test    tables that turn round between two tiles             C5
//   rows_error_test    each cause of error, a reset before each             C7
//   rows_missing_test  reads of tiles at or above TILES among real reads    C2, C7
//   rows_count_test    65,540 runs back to back: cycles passes 2^16         C8
//   rows_closure_test  all of the above in one simulation; fails below 100% coverage
//
//   +PROGS=n  sets of programs for the random tests      +RUNS=n  runs per set
package rows_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import tile_pkg::*;
  import cluster_pkg::*;
  import isa_gen_pkg::*;
  import rows_uvm_pkg::*;

  `include "uvm/rows/tests/rows_base_test.sv"
  `include "uvm/rows/seq/rows_smoke_vseq.sv"
  `include "uvm/rows/tests/rows_smoke_test.sv"
  `include "uvm/rows/seq/rows_random_vseq.sv"
  `include "uvm/rows/tests/rows_random_test.sv"
  `include "uvm/rows/seq/rows_host_vseq.sv"
  `include "uvm/rows/tests/rows_host_test.sv"
  `include "uvm/rows/seq/rows_length_vseq.sv"
  `include "uvm/rows/tests/rows_length_test.sv"
  `include "uvm/rows/seq/rows_xchg_vseq.sv"
  `include "uvm/rows/tests/rows_xchg_test.sv"
  `include "uvm/rows/seq/rows_stall_vseq.sv"
  `include "uvm/rows/tests/rows_stall_test.sv"
  `include "uvm/rows/seq/rows_error_vseq.sv"
  `include "uvm/rows/tests/rows_error_test.sv"
  `include "uvm/rows/seq/rows_missing_vseq.sv"
  `include "uvm/rows/tests/rows_missing_test.sv"
  `include "uvm/rows/seq/rows_count_vseq.sv"
  `include "uvm/rows/tests/rows_count_test.sv"
  `include "uvm/rows/seq/rows_closure_vseq.sv"
  `include "uvm/rows/tests/rows_closure_test.sv"

endpackage
