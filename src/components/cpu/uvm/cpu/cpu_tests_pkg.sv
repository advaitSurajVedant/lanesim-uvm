// cpu_tests_pkg: the UVM tests for the cpu. uvm/README.md is the test plan.
//
//   test                 program                what it runs                          requirement
//   -------------------  ---------------------  ------------------------------------  -----------
//   cpu_smoke_test       cpu_smoke              sets value, ends in pass              the env works
//   cpu_selfcheck_test   cpu_selfcheck          the core checks its own results       C7
//   cpu_ram_test         cpu_ram                words, halves, bytes, whole RAM       C1
//   cpu_ext_test         cpu_ext                0, 1, random waits; code on the bus   C2
//   cpu_status_test      cpu_status             status and value at every width       C3
//   cpu_fault_test       cpu_fault              each fault cause, then a clean run    C4, C5, C6
//   cpu_reset_test       cpu_fault, cpu_ext     reset idle, in RAM, in a bus wait     C6
//   cpu_stream_test      cpu_stream             the input stream: gaps, back to back  C9
//   cpu_stream_reset_test cpu_stream            reset in a wait, between words        C10
//   cpu_stream_ext_test  cpu_stream             the stream with bus traffic, waits    C11
//   cpu_closure_test     all                    all of the above                      C8 (100%)
//   cpu_init_test        cpu_smoke (RAM_INIT)   the program in the RAM from time 0    C12
//   cpu_perf_test        cpu_perf               clocks per instruction class          measurements
//
//   Every test checks the bus rules and the pins through the assertions in sva/cpu_sva.sv.
package cpu_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import cpu_uvm_pkg::*;

  `include "uvm/cpu/tests/cpu_base_test.sv"
  `include "uvm/cpu/seq/cpu_smoke_vseq.sv"
  `include "uvm/cpu/tests/cpu_smoke_test.sv"
  `include "uvm/cpu/tests/cpu_init_test.sv"
  `include "uvm/cpu/seq/cpu_selfcheck_vseq.sv"
  `include "uvm/cpu/tests/cpu_selfcheck_test.sv"
  `include "uvm/cpu/seq/cpu_ram_vseq.sv"
  `include "uvm/cpu/tests/cpu_ram_test.sv"
  `include "uvm/cpu/seq/cpu_ext_vseq.sv"
  `include "uvm/cpu/tests/cpu_ext_test.sv"
  `include "uvm/cpu/seq/cpu_status_vseq.sv"
  `include "uvm/cpu/tests/cpu_status_test.sv"
  `include "uvm/cpu/seq/cpu_fault_vseq.sv"
  `include "uvm/cpu/tests/cpu_fault_test.sv"
  `include "uvm/cpu/seq/cpu_reset_vseq.sv"
  `include "uvm/cpu/tests/cpu_reset_test.sv"
  `include "uvm/cpu/seq/cpu_stream_vseq.sv"
  `include "uvm/cpu/tests/cpu_stream_test.sv"
  `include "uvm/cpu/seq/cpu_stream_reset_vseq.sv"
  `include "uvm/cpu/tests/cpu_stream_reset_test.sv"
  `include "uvm/cpu/seq/cpu_stream_ext_vseq.sv"
  `include "uvm/cpu/tests/cpu_stream_ext_test.sv"
  `include "uvm/cpu/seq/cpu_closure_vseq.sv"
  `include "uvm/cpu/tests/cpu_closure_test.sv"
  `include "uvm/cpu/seq/cpu_perf_vseq.sv"
  `include "uvm/cpu/tests/cpu_perf_test.sv"

endpackage
