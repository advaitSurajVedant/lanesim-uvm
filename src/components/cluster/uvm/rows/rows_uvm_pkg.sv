// rows_uvm_pkg: a UVM environment that checks the cluster row by row.
//
// A virtual sequence loads a random program into every tile and a random exchange table, then
// runs, writes and reads rows through one agent on the cluster's host side. The monitor reports
// what happened; the scoreboard replays it on rows_model (one instruction-set model per tile plus
// the copy of every exchange entry) and checks every row read, the error flag, the cycle count
// and the length of every run. On the tile side the tile agent's responder plays the tiles, with
// an instruction-set model of its own per tile. At the top level real tiles take its place
// (cluster_agent_cfg.tile_responder = 0) and the rest is the same.
//
//                         +--------------------------------------------------------------+
//                         | rows_env                                                     |
//   test                  |   +---------------+  cluster_item  +----------+              |
//    |                    |   | cluster_agent |--sequencer---->| driver   |--> cluster   |
//    v                    |   |               |                | monitor  |<-- (cluster_if)
//  rows_vseq -> rows_vsqr-|-->+---------------+                +----+-----+              |
//                         |                    cluster_obs          |                    |
//                         |           +-----------------------------+                    |
//                         |           v                                                  |
//                         |   rows_scoreboard (rows_model) --rows_info--> rows_coverage  |
//                         |   cluster_tile_agent: cluster_tile_responder <--> cluster's  |
//                         |                       (one isa_model per tile)    tile side  |
//                         +--------------------------------------------------------------+
//
// The tile's program generator (isa_gen_pkg) and model (isa_model) are compiled in from
// src/components/tile/uvm/isa/, unchanged. The number of tiles is the define CLUSTER_TILES (default 3).
`ifndef CLUSTER_TILES
  `define CLUSTER_TILES 3
`endif

package rows_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import tile_pkg::*;
  import cluster_pkg::*;
  import isa_gen_pkg::*;

  localparam int TILES      = `CLUSTER_TILES;
  localparam int LANES      = DEFAULT_LANES;
  localparam int PROG_DEPTH = DEFAULT_PROG_DEPTH;
  localparam int XCHG_DEPTH = DEFAULT_XCHG_DEPTH;

  typedef enum {C_LOAD, C_WRITE, C_READ, C_RUN, C_RESET} item_kind_e;
  typedef enum {O_LOAD, O_ROW_WRITE, O_ROW_READ, O_RUN, O_RESET, O_TILE_PROG, O_TILE_FF} obs_kind_e;
  // Why the cluster raised error (src/components/cluster/README.md, Errors)
  typedef enum {E_TILE, E_LOAD_TILE, E_ROW_TILE, E_XCHG_TILE, E_LEN} error_cause_e;
  localparam int N_CAUSES = 5;

  // A copy entry as the host loads it: each field at the full width of its position in the load
  // word (src/components/cluster/README.md, Loading). The cluster uses the low RW and TW bits.
  typedef struct packed {
    logic [XL_TILE_W-1:0] src_tile;
    logic [XL_ROW_W-1:0]  src_row;
    logic [XL_TILE_W-1:0] dst_tile;
    logic [XL_ROW_W-1:0]  dst_row;
  } xchg_load_t;

  // The fields of an entry, nothing above the bits the cluster uses.
  function automatic xchg_load_t xchg_fields(xchg_entry_t e);
    xchg_load_t f;
    f.src_tile = XL_TILE_W'(e.src_tile);
    f.src_row  = XL_ROW_W'(e.src_row);
    f.dst_tile = XL_TILE_W'(e.dst_tile);
    f.dst_row  = XL_ROW_W'(e.dst_row);
    return f;
  endfunction

  // The stall rule, from the specification alone: entry i reads in a read slot; the row is
  // written XCHG_LAG slots later; a read waits one clock while a write to its tile lands in the
  // same clock. An entry that names a tile at or above TILES uses a slot and reads nothing.
  // Returns S; bursts gets the length of every run of stalls.
  function automatic int unsigned count_stalls(xchg_entry_t es[$], ref int unsigned bursts[$]);
    int writes[$];                    // per clock: the tile written then, or -1
    int unsigned s = 0;
    bursts.delete();
    foreach (es[i]) begin
      bit ok = int'(es[i].src_tile) < TILES && int'(es[i].dst_tile) < TILES;
      int unsigned burst = 0;
      while (ok && writes.size() >= XCHG_LAG &&
             writes[writes.size() - XCHG_LAG] == int'(es[i].src_tile)) begin
        writes.push_back(-1);
        s++;
        burst++;
      end
      if (burst > 0) bursts.push_back(burst);
      writes.push_back(ok ? int'(es[i].dst_tile) : -1);
    end
    return s;
  endfunction

  `include "../tile/uvm/isa/env/isa_model.sv"
  `include "uvm/rows/env/rows_info.sv"
  `include "uvm/rows/env/rows_model.sv"
  `include "uvm/rows/agent/cluster_item.sv"
  `include "uvm/rows/agent/cluster_obs.sv"
  `include "uvm/rows/agent/cluster_agent_cfg.sv"

  typedef uvm_sequencer #(cluster_item) cluster_sequencer;

  `include "uvm/rows/agent/cluster_driver.sv"
  `include "uvm/rows/agent/cluster_monitor.sv"
  `include "uvm/rows/agent/cluster_agent.sv"
  `include "uvm/rows/agent/cluster_tile_responder.sv"
  `include "uvm/rows/agent/cluster_tile_monitor.sv"
  `include "uvm/rows/agent/cluster_tile_agent.sv"
  `include "uvm/rows/env/rows_scoreboard.sv"
  `include "uvm/rows/env/rows_coverage.sv"
  `include "uvm/rows/env/rows_vsqr.sv"
  `include "uvm/rows/env/rows_env.sv"
  `include "uvm/rows/seq/item_seq.sv"
  `include "uvm/rows/seq/rows_set.sv"
  `include "uvm/rows/seq/rows_vseq_base.sv"
  `include "../tile/uvm/isa/env/isa_skip_name_check.sv"

endpackage
