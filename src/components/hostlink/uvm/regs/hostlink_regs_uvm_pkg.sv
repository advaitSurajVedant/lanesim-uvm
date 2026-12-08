// hostlink_regs_uvm_pkg: the UVM environment of the register front-end level: hostlink_regs in
// front of hostlink, the cluster model behind. uvm/README.md (Register front-end level) is the
// test plan.
//
// The bus agent plays the CPU on hostlink_regs' bus. The link level's command and result
// monitors watch, passive, the cmd and rsp wires between hostlink_regs and hostlink, so the link
// level's scoreboard still predicts every action on the cluster's ports and every result.
// hostlink_regs_scoreboard adds the checks of the bus against those wires.
//
//   vseq --> bus agent <--> hostlink_regs <-- cmd, rsp wires --> hostlink <--> cluster model
//                |                              (monitors)                       (monitor)
//                +---------------> hostlink_regs_scoreboard, hostlink_regs_coverage <-----+
//
// hostlink_regs is built with SIZES = TB_SIZES (+define+HOSTLINK_REGS_SIZES=<32-bit value>), a
// value that is not 0, so the read of SIZES is checked.
`ifndef HOSTLINK_REGS_SIZES
  `define HOSTLINK_REGS_SIZES 32'h0A0A_A002
`endif

package hostlink_regs_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"
  import hostlink_pkg::*;
  import hostlink_uvm_pkg::*;

  localparam logic [REG_W-1:0] TB_SIZES = `HOSTLINK_REGS_SIZES;

  // A command as a program writes it into the registers (README, Registers): op, tile and addr
  // at their places in CMD3, data in {CMD2, CMD1, CMD0}. Bits above what the machine uses may be
  // set; hostlink_regs must drop them.
  typedef struct packed {
    cmd_op_e               op;
    logic [C3_TILE_W-1:0]  tile;
    logic [C3_TILE-1:0]    addr;      // CMD3 19:0
    logic [C_DATA_W-1:0]   data;
  } regs_cmd_t;

  // The byte address of a register.
  function automatic logic [31:0] reg_addr(regs_e r);
    return 32'(r) << 2;
  endfunction

  // CMD3 as a store writes it.
  function automatic logic [REG_W-1:0] cmd3_word(regs_cmd_t f);
    return (REG_W'(f.op) << C3_OP) | (REG_W'(f.tile) << C3_TILE) | REG_W'(f.addr);
  endfunction

  // The command c in the registers' form, from the CMD3 table: a LOAD puts its kind in 19:18 and
  // its address in 17:0, any other op its row field in 15:0.
  function automatic regs_cmd_t to_regs(cmd_t c);
    regs_cmd_t f;
    int unsigned kind  = c.addr >> LADDR_W;
    int unsigned laddr = c.addr & ((1 << LADDR_W) - 1);
    int unsigned rowf  = c.addr & ((1 << ROWF_W) - 1);
    f.op   = c.op;
    f.tile = C3_TILE_W'(c.tile);
    f.addr = c.op == CMD_LOAD ? C3_TILE'((kind << C3_KIND) | laddr) : C3_TILE'(rowf);
    f.data = C_DATA_W'(c.data);
    return f;
  endfunction

  `uvm_analysis_imp_decl(_wire)
  `uvm_analysis_imp_decl(_bus)

  `include "uvm/regs/agent/hostlink_regs_cfg.sv"
  `include "uvm/regs/agent/hostlink_bus_item.sv"
  `include "uvm/regs/agent/hostlink_bus_obs.sv"
  `include "uvm/regs/agent/hostlink_bus_driver.sv"
  `include "uvm/regs/agent/hostlink_bus_monitor.sv"
  `include "uvm/regs/agent/hostlink_bus_agent.sv"
  `include "uvm/regs/env/hostlink_regs_scoreboard.sv"
  `include "uvm/regs/env/hostlink_regs_coverage.sv"
  `include "uvm/regs/env/hostlink_regs_vsqr.sv"
  `include "uvm/regs/env/hostlink_regs_env.sv"
  `include "uvm/regs/seq/hostlink_bus_seq.sv"
  `include "uvm/regs/seq/hostlink_regs_vseq_base.sv"

endpackage
