// isa_uvm_pkg: a UVM environment that checks a pipelined tile instruction by instruction.
//
// The tile under test is v1, or v2 in a build with +define+ISA_V2 (`make isa-regress-v2`); the
// diagram says v1 for either. g_dut and g_banks (isa_gen_pkg) say which.
//
// Two tiles sit side by side, each behind its own agent: v0 (the single-cycle reference, wrapped to
// the same host port) and v1 (the pipeline under test). A virtual sequence sends every host
// operation to both: load a program, write rows, run, read rows back. Each agent's monitor watches
// its tile's host port and reports what happened; the scoreboard replays those observations on an
// instruction-set model (isa_model) and checks every row read, every error flag and every cycle
// count, separately for each tile.
//
//                         +----------------------------------------------------------+
//                         | isa_env                                                  |
//   test                  |   +-------------+   host_item   +-----------+            |
//    |                    |   | agent v0    |--sequencer--->| driver    |--> v0 tile |
//    v                    |   |             |               | monitor   |<--         |
//  isa_vseq ---> isa_vsqr-|-->+-------------+               +-----------+            |
//  (same items            |   | agent v1    |--sequencer--->| driver    |--> v1 tile |
//   to both)              |   |             |               | monitor   |<--         |
//                         |   +-------------+               +-----+-----+            |
//                         |                       host_obs        |                  |
//                         |              +------------------------+--------+         |
//                         |              v                                 v         |
//                         |   isa_scoreboard (a model per tile)    isa_coverage (v1) |
//                         +----------------------------------------------------------+
//
// Why a model and not just v0 == v1: if the model, v0 and v1 all agree, the instruction set, the
// reference and the pipeline are right; if only v1 disagrees, the pipeline is wrong; if v0 and v1
// agree but not with the model, the reading of the spec is wrong, and the log says which.
package isa_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import lanesim_pkg::*;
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
