// design_uvm_pkg: a UVM environment that runs a design split over the cluster, 64 tests at once,
// against 64 copies of the design's own RTL.
//
// It is the tile's design-level environment (tile/uvm/design/) with the cluster in the tile's
// place. The lane stimulus, the transactions, the reference monitor, the scoreboard and the base
// test are the tile's classes, compiled in unchanged. Only the driver (which loads the cluster
// and writes every input row of every tile) and the monitor (on cluster_if) are the cluster's.
//
//            +-----------+   cycle_item   +---------------+   cluster ports  +-----------------+
//   test --> | batch_seq | -------------> | design_driver | ---------------> | cluster (tiles, |
//            +-----------+   (64 lanes)   +---------------+                  |  exchange)      |
//                                                |  same inputs              +-----------------+
//                                                v                                 | design_monitor
//                                         +-------------+  ref_monitor   +------------------+
//                                         |  ref_lanes  | -------------> | lanes_scoreboard |
//                                         | (64 x RTL)  |                +------------------+
//                                         +-------------+
//
// The map comes from the compiler (cluster_map_pkg, which also exports the lane-level names as
// design_map_pkg). The tile's base test creates a lanes_env; here that name is design_env.
package design_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import tile_pkg::*;
  import cluster_pkg::*;
  import cluster_map_pkg::*;

  localparam int LANES = DEFAULT_LANES;

  typedef bit [N_IN-1:0]  in_vec_t;
  typedef bit [N_OUT-1:0] out_vec_t;

  `include "../tile/uvm/design/seq/lane_stim.sv"
  `include "../tile/uvm/design/agent/cycle_item.sv"
  `include "../tile/uvm/design/agent/cycle_result.sv"
  `include "../tile/uvm/design/agent/lanes_cfg.sv"

  typedef uvm_sequencer #(cycle_item) lanes_sequencer;

  `include "../tile/uvm/design/seq/batch_seq.sv"
  `include "uvm/design/agent/design_driver.sv"
  `include "uvm/design/agent/design_monitor.sv"
  `include "../tile/uvm/design/agent/ref_monitor.sv"
  `include "../tile/uvm/design/env/lanes_scoreboard.sv"
  `include "uvm/design/env/design_env.sv"

  typedef design_env lanes_env;

  `include "../tile/uvm/design/env/skip_name_check.sv"
  `include "../tile/uvm/design/tests/lanes_base_test.sv"

endpackage
