// hostlink_tests_pkg: the UVM tests for the hostlink. uvm/README.md is the test plan.
//
//   test                        what it runs                                       requirement
//   --------------------------  -------------------------------------------------  -----------
//   hostlink_smoke_test         each command a few times, by hand                  the env works
//   hostlink_traffic_test       random commands, gaps, host stalls, run lengths    H1
//   hostlink_ratio_test         random traffic at 1:4, 1:2, 1:1, 2:1, 4:1, other   H2
//   hostlink_backpressure_test  the host stops; long host stalls; long runs        H3
//   hostlink_reset_test         reset while both FIFOs hold words, 8 times         H5
//   hostlink_cmds_test          command x previous command, every tile and kind   H6
//   hostlink_order_test         RUN and READ mixed, slow host                      H7
//   hostlink_closure_test       all of the above in one simulation                 coverage 100%
//   hostlink_perf_test          READ latency, clocks per simulated cycle           measurements
//
//   Every test checks H4 (pointers in Gray code) through the assertions in sva/hostlink_sva.sv.
package hostlink_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import hostlink_pkg::*;
  import hostlink_uvm_pkg::*;

  `include "uvm/hostlink/tests/hostlink_base_test.sv"
  `include "uvm/hostlink/seq/hostlink_smoke_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_smoke_test.sv"
  `include "uvm/hostlink/tests/hostlink_traffic_test.sv"
  `include "uvm/hostlink/seq/hostlink_ratio_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_ratio_test.sv"
  `include "uvm/hostlink/seq/hostlink_backpressure_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_backpressure_test.sv"
  `include "uvm/hostlink/seq/hostlink_reset_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_reset_test.sv"
  `include "uvm/hostlink/seq/hostlink_cmds_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_cmds_test.sv"
  `include "uvm/hostlink/seq/hostlink_order_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_order_test.sv"
  `include "uvm/hostlink/seq/hostlink_closure_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_closure_test.sv"
  `include "uvm/hostlink/seq/hostlink_perf_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_perf_test.sv"

endpackage
