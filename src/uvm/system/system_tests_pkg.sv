// system_tests_pkg: the accumulator's lane tests and coverage (src/components/tile/uvm/design/), compiled
// unchanged, and the system's sequences and tests.
package system_tests_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import tile_pkg::*;
  import cluster_pkg::load_sel_e, cluster_pkg::LOAD_FF_BASE, cluster_pkg::LOAD_XCHG, cluster_pkg::LOAD_PROG;
  import hostlink_pkg::cmd_t, hostlink_pkg::cmd_op_e;
  import hostlink_pkg::TILE_W, hostlink_pkg::ROW_AW, hostlink_pkg::ROWF_W, hostlink_pkg::LADDR_W, hostlink_pkg::DATA_W;
  import hostlink_pkg::CMD_WRITE, hostlink_pkg::CMD_RUN, hostlink_pkg::CMD_READ;
  import hostlink_uvm_pkg::*;
  import cluster_map_pkg::*;
  import system_uvm_pkg::*;

  `include "tile/uvm/design/seq/acc_stim.sv"
  `include "tile/uvm/design/seq/acc_random_stim.sv"
  `include "tile/uvm/design/seq/acc_overflow_stim.sv"
  `include "tile/uvm/design/seq/acc_hold_stim.sv"
  `include "tile/uvm/design/seq/acc_reset_stim.sv"
  `include "tile/uvm/design/seq/acc_count_stim.sv"
  `include "tile/uvm/design/seq/acc_walk_stim.sv"
  `include "tile/uvm/design/seq/acc_max_stim.sv"
  `include "tile/uvm/design/seq/acc_idle_stim.sv"
  `include "tile/uvm/design/env/acc_coverage.sv"
  `include "tile/uvm/design/tests/acc_base_test.sv"

  `include "uvm/system/seq/system_ratio_vseq.sv"
  `include "uvm/system/seq/system_slow_host_vseq.sv"
  `include "uvm/system/seq/system_run_vseq.sv"
  `include "uvm/system/seq/system_reset_vseq.sv"
  `include "uvm/system/seq/system_error_vseq.sv"
  `include "uvm/system/seq/system_tile_error_vseq.sv"
  `include "uvm/system/seq/system_neighbour_vseq.sv"
  `include "uvm/system/seq/system_closure_vseq.sv"
  `include "uvm/system/seq/system_perf_vseq.sv"

  `include "uvm/system/tests/system_base_test.sv"
  `include "uvm/system/tests/sys_smoke_test.sv"
  `include "uvm/system/tests/sys_random_test.sv"
  `include "uvm/system/tests/sys_ratio_test.sv"
  `include "uvm/system/tests/sys_slow_host_test.sv"
  `include "uvm/system/tests/sys_run_test.sv"
  `include "uvm/system/tests/sys_reset_test.sv"
  `include "uvm/system/tests/sys_error_test.sv"
  `include "uvm/system/tests/sys_tile_error_test.sv"
  `include "uvm/system/tests/sys_neighbour_test.sv"
  `include "uvm/system/tests/sys_closure_test.sv"
  `include "uvm/system/tests/sys_perf_test.sv"

endpackage
