// hostlink_regs_tests_pkg: the UVM tests of the register front-end level. uvm/README.md
// (Register front-end level) is the test plan.
//
//   test                         what it runs                                        requirement
//   ---------------------------  --------------------------------------------------  -----------
//   hostlink_regs_smoke_test     each command by hand, each result read back         R1, R2
//   hostlink_regs_traffic_test   random at 4 clock ratios, slow cluster, pushes wait  R3
//   hostlink_regs_wait_test      result reads wait for a READ, for RUNs; pushes wait  R4
//   hostlink_regs_poll_test      a program that only polls STATUS: nothing waits      R5
//   hostlink_regs_reset_test     reset idle, in a waiting push, in a waiting read     R6
//   hostlink_regs_access_test    other offsets, partial byte enables, read-only       R7
//   hostlink_regs_closure_test   all of the above in one simulation                   coverage 100%
//   hostlink_regs_perf_test      host clocks per command and per simulated cycle      measurements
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
  `include "uvm/regs/seq/hostlink_regs_traffic_vseq.sv"
  `include "uvm/regs/tests/hostlink_regs_traffic_test.sv"
  `include "uvm/regs/seq/hostlink_regs_wait_vseq.sv"
  `include "uvm/regs/tests/hostlink_regs_wait_test.sv"
  `include "uvm/regs/seq/hostlink_regs_poll_vseq.sv"
  `include "uvm/regs/tests/hostlink_regs_poll_test.sv"
  `include "uvm/regs/seq/hostlink_regs_reset_vseq.sv"
  `include "uvm/regs/tests/hostlink_regs_reset_test.sv"
  `include "uvm/regs/seq/hostlink_regs_access_vseq.sv"
  `include "uvm/regs/tests/hostlink_regs_access_test.sv"
  `include "uvm/regs/seq/hostlink_regs_closure_vseq.sv"
  `include "uvm/regs/tests/hostlink_regs_closure_test.sv"
  `include "uvm/regs/seq/hostlink_regs_perf_vseq.sv"
  `include "uvm/regs/tests/hostlink_regs_perf_test.sv"

endpackage
