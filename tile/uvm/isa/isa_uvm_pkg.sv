// isa_uvm_pkg: a UVM environment that checks the tile instruction by instruction.
//
// A virtual sequence sends host operations to the tile through one agent: load a program, write
// rows, run, read rows back. The agent's monitor watches the host port and reports what happened;
// the scoreboard replays those observations on an instruction-set model (isa_model) and checks
// every row read, every error flag and every cycle count.
//
//                         +-----------------------------------------------------------+
//                         | isa_env                                                   |
//   test                  |   +-------------+   host_item   +-----------+             |
//    |                    |   | tile_agent  |--sequencer--->| driver    |--> tile     |
//    v                    |   |             |               | monitor   |<-- (tile_if)|
//  isa_vseq ---> isa_vsqr-|-->+-------------+               +-----+-----+             |
//                         |                       host_obs        |                   |
//                         |              +------------------------+--------+          |
//                         |              v                                 v          |
//                         |   isa_scoreboard (isa_model)             isa_coverage     |
//                         +-----------------------------------------------------------+
//
// The model is written from the instruction set alone (tile/README.md) and knows nothing about
// the pipeline: no stages, no forwarding, no banks of memory. A row that differs from the model
// is a tile bug or a wrong reading of the spec, and the log says which program and run.
package isa_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import tile_pkg::*;
  import isa_gen_pkg::*;

  localparam int LANES      = DEFAULT_LANES;
  localparam int PROG_DEPTH = 1024;

  typedef enum {H_PROG, H_WRITE, H_RUN, H_READ} host_kind_e;

  `include "uvm/isa/agent/host_item.sv"

  // One thing a monitor saw on a tile's host port.
  typedef enum {O_PROG_WRITE, O_ROW_WRITE, O_RUN, O_ROW_READ} obs_kind_e;

  `include "uvm/isa/agent/host_obs.sv"
  `include "uvm/isa/env/isa_model.sv"
  `include "uvm/isa/agent/tile_agent_cfg.sv"

  typedef uvm_sequencer #(host_item) tile_sequencer;

  `include "uvm/isa/agent/tile_driver.sv"
  `include "uvm/isa/agent/tile_monitor.sv"
  `include "uvm/isa/agent/tile_agent.sv"
  `include "uvm/isa/env/isa_scoreboard.sv"

  typedef enum {SK_CONST, SK_ROW, SK_FF_CUR, SK_FF_NEXT} src_kind_e;
  typedef enum {TT_ZERO, TT_ONE, TT_COPY, TT_OTHER} tt_kind_e;

  `include "uvm/isa/env/isa_coverage.sv"
  `include "uvm/isa/env/isa_vsqr.sv"
  `include "uvm/isa/env/isa_env.sv"
  `include "uvm/isa/seq/host_seq.sv"
  `include "uvm/isa/seq/isa_vseq_base.sv"
  `include "uvm/isa/seq/isa_random_vseq.sv"
  `include "uvm/isa/env/isa_skip_name_check.sv"

endpackage
