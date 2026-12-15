// hostlink_regs_sva: assertions bound into hostlink_regs, on host_clk.
//
//   a_ready_valid    bus_ready only with bus_valid
//   a_reset_quiet    bus_ready, cmd_valid and rsp_ready low while rst_n is low and in the first
//                    clock after it rises
//   a_one_push       cmd_valid only during a CMD3 write; a push exactly in the clock that ends a
//                    CMD3 write, and in no other
//   a_one_take       rsp_ready only during an RSP1 read; a take exactly in the clock that ends an
//                    RSP1 read, and in no other
//   a_push_now       a CMD3 write with cmd_ready high (out of reset) ends in that clock
//   a_take_now       an RSP0 or RSP1 read with rsp_valid high (out of reset) ends in that clock
//   a_cmd_stable     a command offered and not taken stays offered and unchanged
//
// The register table is src/components/hostlink/README.md (Register front-end). The assertions read the ports
// only.
`ifndef HOSTLINK_SVA_ERR
`ifdef LANESIM_UVM
  `define HOSTLINK_SVA_ERR(msg) `uvm_error("HOSTLINK_SVA", msg)
`else
  `define HOSTLINK_SVA_ERR(msg) $error("HOSTLINK_SVA: %s", msg);
`endif
`endif

module hostlink_regs_sva
`ifdef LANESIM_UVM
  import uvm_pkg::*;
`endif
  import hostlink_pkg::*;
(
  input logic        host_clk,
  input logic        rst_n,
  input logic        bus_valid,
  input logic        bus_ready,
  input logic [31:0] bus_addr,
  input logic [3:0]  bus_wstrb,
  input logic        cmd_valid,
  input logic        cmd_ready,
  input cmd_t        cmd,
  input logic        rsp_valid,
  input logic        rsp_ready
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  logic is_push, is_rsp, is_rsp1, quiet;
  logic rst_q;                     // rst_n one clock ago
  assign is_push = bus_valid && bus_wstrb == 4'b1111 && regs_e'(bus_addr[4:2]) == R_CMD3;
  assign is_rsp1 = bus_valid && bus_wstrb == 4'b0000 && regs_e'(bus_addr[4:2]) == R_RSP1;
  assign is_rsp  = is_rsp1 || (bus_valid && bus_wstrb == 4'b0000 && regs_e'(bus_addr[4:2]) == R_RSP0);
  assign quiet   = !rst_n || !rst_q;

  always_ff @(posedge host_clk or negedge rst_n) begin
    if (!rst_n) rst_q <= 1'b0;
    else        rst_q <= 1'b1;
  end

  a_ready_valid: assert property (@(posedge host_clk) bus_ready |-> bus_valid)
    else `HOSTLINK_SVA_ERR("bus_ready without bus_valid")
  a_reset_quiet: assert property (@(posedge host_clk) quiet |-> !(bus_ready || cmd_valid || rsp_ready))
    else `HOSTLINK_SVA_ERR("bus_ready, cmd_valid or rsp_ready high in reset or the clock after it")
  a_one_push: assert property (@(posedge host_clk) disable iff (!rst_n)
                               (cmd_valid |-> is_push) and
                               ((cmd_valid && cmd_ready) == (is_push && bus_ready)))
    else `HOSTLINK_SVA_ERR($sformatf("push %0d, CMD3 write %0d ending %0d: a push must be the clock that ends a CMD3 write",
                                     cmd_valid && cmd_ready, is_push, bus_ready))
  a_one_take: assert property (@(posedge host_clk) disable iff (!rst_n)
                               (rsp_ready |-> is_rsp1) and
                               ((rsp_valid && rsp_ready) == (is_rsp1 && bus_ready)))
    else `HOSTLINK_SVA_ERR($sformatf("take %0d, RSP1 read %0d ending %0d: a take must be the clock that ends an RSP1 read",
                                     rsp_valid && rsp_ready, is_rsp1, bus_ready))
  a_push_now: assert property (@(posedge host_clk) disable iff (!rst_n)
                               is_push && cmd_ready && !quiet |-> bus_ready)
    else `HOSTLINK_SVA_ERR("a CMD3 write waited while the command FIFO had room")
  a_take_now: assert property (@(posedge host_clk) disable iff (!rst_n)
                               is_rsp && rsp_valid && !quiet |-> bus_ready)
    else `HOSTLINK_SVA_ERR("a result read waited while a result was there")
  a_cmd_stable: assert property (@(posedge host_clk) disable iff (!rst_n)
                                 cmd_valid && !cmd_ready |=> cmd_valid && $stable(cmd))
    else `HOSTLINK_SVA_ERR("a command offered to the hostlink was withdrawn or changed before it was taken")

  c_push_wait: cover property (@(posedge host_clk) disable iff (!rst_n) is_push && !cmd_ready);
  c_take_wait: cover property (@(posedge host_clk) disable iff (!rst_n) is_rsp && !rsp_valid);
endmodule

bind hostlink_regs hostlink_regs_sva u_sva (
  .host_clk, .rst_n, .bus_valid, .bus_ready, .bus_addr, .bus_wstrb,
  .cmd_valid, .cmd_ready, .cmd, .rsp_valid, .rsp_ready
);
