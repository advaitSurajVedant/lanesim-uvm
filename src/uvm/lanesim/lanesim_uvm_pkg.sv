// lanesim_uvm_pkg: the judge of the whole machine (src/uvm/README.md, Machine). The testbench
// runs the design's original Verilog (ref_lanes.sv, 64 lanes) beside lanesim and compares row by
// row: checks K0 to K5. One build per design: cluster_map_pkg is the build's design.
//
//            +------+  image, plan   +----------------------------------------------------+
//   test --> | vseq | --> stream --> | lanesim: cpu (firmware) -> hostlink_regs -> system |
//            +------+     agent      +----------------------------------------------------+
//              |  |                    | cmd, rsp wires    | backdoor        | pins
//              |  |                    v                   v                 v
//              |  |             cmd + rsp monitors    cycle monitor     pin monitor
//              |  |                    |                   |                 |
//              |  +-> plan model ----> scoreboard K0 to K5 <-----------------+   coverage: every monitor
//              |                           ^
//              +--> reference agent -------+   (ref_lanes x REF_COPIES, Verilator)
//
// Reused, compiled unchanged: the cpu's stream agent, item and sequence (cpu_uvm_pkg); the
// hostlink's command and result agents (hostlink_uvm_pkg). New here: the plan model, the
// reference agent, the cycle monitor and its backdoor probes, the bus monitor (the cpu's loads
// and stores, by register), the scoreboard, the sequences.
package lanesim_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import hostlink_pkg::cmd_t, hostlink_pkg::CMD_WRITE, hostlink_pkg::CMD_RUN, hostlink_pkg::CMD_READ;
  import hostlink_pkg::CMD_LOAD;
  import hostlink_pkg::TILE_W, hostlink_pkg::ROWF_W, hostlink_pkg::KIND_W, hostlink_pkg::LADDR_W;
  import hostlink_pkg::ADDR_W, hostlink_pkg::DATA_W;
  import tile_pkg::AW, tile_pkg::ROWS, tile_pkg::RW, tile_pkg::IW;
  import cluster_pkg::TW, cluster_pkg::MAX_TILES, cluster_pkg::XW, cluster_pkg::XLW;
  import cluster_pkg::LW, cluster_pkg::XL_ROW, cluster_pkg::XL_TILE, cluster_pkg::XL_HALF;
  import hostlink_pkg::regs_e, hostlink_pkg::R_SIZES;
  import system_pkg::SZ_TILES, system_pkg::SZ_TILES_W, system_pkg::SZ_AW, system_pkg::SZ_AW_W;
  import system_pkg::SZ_PROG, system_pkg::SZ_XCHG, system_pkg::SZ_LOG_W;
  import hostlink_uvm_pkg::hostlink_obs, hostlink_uvm_pkg::hostlink_cmd_agent, hostlink_uvm_pkg::hostlink_rsp_agent;
  import cpu_uvm_pkg::cpu_cfg, cpu_uvm_pkg::cpu_stream_agent, cpu_uvm_pkg::cpu_stream_sequencer;
  import cpu_uvm_pkg::cpu_stream_seq, cpu_uvm_pkg::cpu_obs;
  import cluster_map_pkg::*;

  localparam int LANES       = 64;
  localparam int NFF         = N_FF > 0 ? N_FF : 1;
  localparam int PROG_WORDS  = tile_pkg::DEFAULT_PROG_DEPTH;  // words of a tile's program memory (lanesim's PROG_DEPTH)
  localparam int XCHG_WORDS  = cluster_pkg::DEFAULT_XCHG_DEPTH;  // entries of the exchange table (lanesim's XCHG_DEPTH)
  // the cluster's load kinds (src/components/cluster/README.md, Loading)
  localparam int LD_PROG     = 0;
  localparam int LD_FF_BASE  = 1;
  localparam int LD_XCHG     = 2;
  localparam int LD_XCHG_LEN = 3;
  // The image's words (src/components/compiler/README.md, The image). A row word, and each of the
  // two words of a copy entry, holds a row field and a tile where one half of the copy entry's
  // load word does (cluster_pkg::XL_*): the row field from bit IMG_FIELD, the tile from IMG_TILE.
  localparam int IMG_FIELD   = XL_ROW;
  localparam int IMG_TILE    = XL_TILE;
  localparam logic [31:0] IMG_MARK = 32'h4C53_4D32;   // the image's first word, LSM2

  `include "uvm/lanesim/agent/lanesim_image.sv"
  `include "uvm/lanesim/agent/lanesim_probe.sv"
  `include "uvm/lanesim/agent/lanesim_cfg.sv"
  `include "uvm/lanesim/env/lanesim_plan.sv"
  `include "uvm/lanesim/agent/lanesim_end.sv"
  `include "uvm/lanesim/agent/lanesim_expect.sv"
  `include "uvm/lanesim/agent/lanesim_pin_monitor.sv"
  `include "uvm/lanesim/agent/lanesim_bus_obs.sv"
  `include "uvm/lanesim/agent/lanesim_bus_monitor.sv"
  `include "uvm/lanesim/agent/lanesim_cycle_obs.sv"
  `include "uvm/lanesim/agent/lanesim_cycle_monitor.sv"
  `include "uvm/lanesim/ref/lanesim_ref_item.sv"
  `include "uvm/lanesim/ref/lanesim_ref_driver.sv"
  `include "uvm/lanesim/ref/lanesim_ref_monitor.sv"
  `include "uvm/lanesim/ref/lanesim_ref_agent.sv"
  `include "uvm/lanesim/ref/lanesim_ref_seq.sv"
  `include "uvm/lanesim/env/lanesim_scoreboard.sv"
  `include "uvm/lanesim/env/lanesim_coverage.sv"
  `include "uvm/lanesim/env/lanesim_perf.sv"
  `include "uvm/lanesim/env/lanesim_vsqr.sv"
  `include "uvm/lanesim/env/lanesim_env.sv"
  `include "uvm/lanesim/seq/lanesim_vseq_base.sv"
endpackage
