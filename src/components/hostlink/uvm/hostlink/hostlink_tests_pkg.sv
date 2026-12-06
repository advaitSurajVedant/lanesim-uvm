// hostlink_tests_pkg: the UVM tests for the hostlink. uvm/README.md is the test plan.
//
//   test                        what it runs                                       requirement
//   --------------------------  -------------------------------------------------  -----------
//   hostlink_smoke_test         each command a few times, by hand                  the env works
//   hostlink_traffic_test       random commands, gaps, host stalls, run lengths    H1
//   hostlink_ratio_test         random traffic at 1:4, 1:2, 1:1, 2:1, 4:1, other   H2
//   hostlink_backpressure_test  the host stops; long host stalls; long runs        H3
//   hostlink_reset_test         reset with words queued, in a RUN, in flight       H5
//   hostlink_cmds_test          command x previous command, every tile and kind   H6
//   hostlink_order_test         READ around a WRITE, READ RUN READ, all mixed      H7
//   hostlink_burst_test         READ bursts of 1 to 40, one per cluster clock      H9
//   hostlink_run_test           RUN counts 0 to 200, early stop, barrier           H10
//   hostlink_cycles_test        cycles from chosen values: every bit, the wrap     H10
//   hostlink_load_test          LOAD behind READs and WRITEs                       H11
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
  `include "uvm/hostlink/seq/hostlink_burst_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_burst_test.sv"
  `include "uvm/hostlink/seq/hostlink_run_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_run_test.sv"
  `include "uvm/hostlink/tests/hostlink_cycles_test.sv"
  `include "uvm/hostlink/seq/hostlink_load_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_load_test.sv"
  `include "uvm/hostlink/seq/hostlink_closure_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_closure_test.sv"
  `include "uvm/hostlink/seq/hostlink_perf_vseq.sv"
  `include "uvm/hostlink/tests/hostlink_perf_test.sv"

endpackage
