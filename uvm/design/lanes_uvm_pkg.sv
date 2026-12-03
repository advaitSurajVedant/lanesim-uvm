// lanes_uvm_pkg: a UVM environment that runs 64 tests at once on a LaneSim tile.
//
// Each lane of the tile runs its own test: a lane_stim object picks that lane's inputs every
// simulated cycle. The same inputs also drive 64 copies of the original RTL in this simulator
// (ref_lanes), and the scoreboard checks, lane by lane and cycle by cycle:
//   1. the tile's outputs equal the reference RTL's outputs  -> the tile and compiler are right
//   2. every output named fail* is 0                          -> the design's own checks hold
//
//            +-----------+   cycle_item   +--------------+   host port   +-----------------+
//   test --> | batch_seq | -------------> | lanes_driver | ------------> | tile (v1 or v0) |
//            +-----------+   (64 lanes)   +--------------+               +-----------------+
//                                                |  same inputs                  | tile_monitor
//                                                v                               v
//                                         +-------------+  ref_monitor   +------------------+
//                                         |  ref_lanes  | -------------> | lanes_scoreboard |
//                                         | (64 x RTL)  |                +------------------+
//                                         +-------------+
//
// Nothing here knows about the accumulator: design-specific stimulus and tests live in their own
// package (uvm/design/acc_tests_pkg.sv), and the row map comes from the compiler (design_map_pkg).
package lanes_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import lanesim_pkg::*;
  import design_map_pkg::*;

  localparam int LANES = DEFAULT_LANES;

  typedef bit [N_IN-1:0]  in_vec_t;
  typedef bit [N_OUT-1:0] out_vec_t;

  `include "uvm/design/seq/lane_stim.sv"
  `include "uvm/design/agent/cycle_item.sv"
  `include "uvm/design/agent/cycle_result.sv"
  `include "uvm/design/agent/lanes_cfg.sv"

  typedef uvm_sequencer #(cycle_item) lanes_sequencer;

  `include "uvm/design/seq/batch_seq.sv"
  `include "uvm/design/agent/lanes_driver.sv"
  `include "uvm/design/agent/tile_monitor.sv"
  `include "uvm/design/agent/ref_monitor.sv"
  `include "uvm/design/env/lanes_scoreboard.sv"
  `include "uvm/design/env/lanes_env.sv"
  `include "uvm/design/env/skip_name_check.sv"
  `include "uvm/design/tests/lanes_base_test.sv"

endpackage
