// system_uvm_pkg: a UVM environment in which a controller, the stand-in for a main controller
// CPU, runs a compiled design through the hostlink on the real cluster, 64 tests at once,
// against 64 copies of the design's own RTL.
//
//            +---------+ system_cycle_item +------------+ hostlink commands +---------------------+
//   test --> |  vseq,  | ----------------> | controller | ----------------> | system: hostlink +  |
//            |batch_seq|                   | (driver)   | <---------------- | cluster (tiles)     |
//            +---------+                   +------------+  results (rsp)    +---------------------+
//                                            |   |  rows of a cycle           |  boundary monitors
//                         same inputs, N clk |   v                            v
//                                       +-----------+ ref_monitor +-------------------+ +----------+
//                                       | ref_lanes | ----------> | system_scoreboard | | coverage |
//                                       +-----------+             +-------------------+ +----------+
//
// Reused, compiled unchanged: from the hostlink, the command and result agents, the cluster
// monitor and the interface (hostlink_uvm_pkg, hostlink_if); from the tile, the lane stimulus,
// the transactions, the reference monitor, the design-level scoreboard and the base test
// (src/components/tile/uvm/design/); from the compiler, the map of the split design (cluster_map_pkg). New here:
// the controller, the boundary monitor, the link checks, the coverage and the sequences.
package system_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import tile_pkg::*;
  import cluster_pkg::load_sel_e, cluster_pkg::LOAD_PROG, cluster_pkg::LOAD_FF_BASE;
  import cluster_pkg::LOAD_XCHG, cluster_pkg::LOAD_XCHG_LEN, cluster_pkg::XW, cluster_pkg::MAX_TILES;
  import cluster_pkg::HOST_RD_LAT, cluster_pkg::TW, cluster_pkg::LAW, cluster_pkg::LW, cluster_pkg::XLW;
  import hostlink_pkg::cmd_t, hostlink_pkg::cmd_op_e, hostlink_pkg::RB_DEPTH;
  import hostlink_pkg::TILE_W, hostlink_pkg::ROW_AW, hostlink_pkg::ROWF_W, hostlink_pkg::LADDR_W;
  import hostlink_pkg::ADDR_W, hostlink_pkg::DATA_W;
  import hostlink_pkg::CMD_WRITE, hostlink_pkg::CMD_RUN, hostlink_pkg::CMD_READ, hostlink_pkg::CMD_LOAD;
  import hostlink_uvm_pkg::*;
  import cluster_map_pkg::*;

  localparam int LANES = DEFAULT_LANES;

  typedef bit [N_IN-1:0]  in_vec_t;
  typedef bit [N_OUT-1:0] out_vec_t;

  `uvm_analysis_imp_decl(_sys_hl)
  `uvm_analysis_imp_decl(_sys_bnd)
  `uvm_analysis_imp_decl(_sys_link)
  `uvm_analysis_imp_decl(_sys_tile)

  `include "tile/uvm/design/seq/lane_stim.sv"
  `include "tile/uvm/design/agent/cycle_item.sv"
  `include "tile/uvm/design/agent/cycle_result.sv"
  `include "tile/uvm/design/agent/lanes_cfg.sv"
  `include "tile/uvm/design/seq/batch_seq.sv"
  `include "tile/uvm/design/agent/ref_monitor.sv"
  `include "tile/uvm/design/env/lanes_scoreboard.sv"
  `include "tile/uvm/design/env/skip_name_check.sv"

  `include "uvm/system/agent/system_cfg.sv"
  `include "uvm/system/agent/system_cycle_item.sv"
  `include "uvm/system/agent/system_link_item.sv"
  `include "uvm/system/agent/system_expect.sv"
  `include "uvm/system/agent/system_ref_job.sv"
  `include "uvm/system/agent/system_boundary_obs.sv"
  `include "uvm/system/agent/system_boundary_monitor.sv"
  `include "uvm/system/agent/system_tile_obs.sv"
  `include "uvm/system/agent/system_tile_monitor.sv"
  `include "uvm/system_cluster/design/agent/design_xchg_word.sv"
  `include "uvm/system/agent/system_controller.sv"
  `include "uvm/system/env/system_perf.sv"
  `include "uvm/system/env/system_sequencer.sv"
  `include "uvm/system/env/system_scoreboard.sv"
  `include "uvm/system/env/system_coverage.sv"
  `include "uvm/system/env/system_env.sv"

  typedef system_env lanes_env;

  `include "tile/uvm/design/tests/lanes_base_test.sv"
  `include "uvm/system/seq/system_vseq_base.sv"

endpackage
