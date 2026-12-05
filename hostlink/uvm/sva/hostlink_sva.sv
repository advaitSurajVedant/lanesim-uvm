// hostlink_sva: assertions bound into the hostlink's FIFOs and its executor.
//
//   hostlink_fifo_sva, in each FIFO (both clocks)
//     a_no_write_when_full     a word is written only while fewer than DEPTH are held
//     a_no_read_when_empty     a word is read only while one is held
//     a_wptr_one_bit           the write pointer that crosses to the read clock changes at most
//     a_rptr_one_bit           1 bit per clock of its own side (Gray code); same for the read one
//     a_w_stable, a_r_stable   valid/ready: a word offered and not taken stays offered, unchanged
//   hostlink_exec_sva, in the executor (cluster clock)
//     a_idle_cluster_only      the cluster is loaded, written, read or started only while busy is low
//     a_one_action             at most one of load_we, row_we, row_re, start per clock
//
// The FIFO's word count is worked out from both binary pointers directly. That is fine in a
// simulation and is not how the FIFO itself knows it.
`ifdef LANESIM_UVM
  `define HOSTLINK_SVA_ERR(msg) `uvm_error("HOSTLINK_SVA", msg)
`else
  `define HOSTLINK_SVA_ERR(msg) $error("HOSTLINK_SVA: %s", msg);
`endif

module hostlink_fifo_sva
`ifdef LANESIM_UVM
  import uvm_pkg::*;
`endif
#(
  parameter int WIDTH = 64,
  parameter int DEPTH = 16
) (
  input logic                     wclk,
  input logic                     wrst_n,
  input logic                     w_valid,
  input logic                     w_ready,
  input logic [WIDTH-1:0]         w_data,
  input logic                     rclk,
  input logic                     rrst_n,
  input logic                     r_valid,
  input logic                     r_ready,
  input logic [WIDTH-1:0]         r_data,
  input logic [$clog2(DEPTH):0]   wbin,
  input logic [$clog2(DEPTH):0]   rbin,
  input logic [$clog2(DEPTH):0]   wgray,
  input logic [$clog2(DEPTH):0]   rgray
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  localparam int AW = $clog2(DEPTH);
  logic [AW:0] words;
  assign words = wbin - rbin;

  a_no_write_when_full: assert property (@(posedge wclk) disable iff (!wrst_n)
                                         w_valid && w_ready |-> words < (AW + 1)'(DEPTH))
    else `HOSTLINK_SVA_ERR($sformatf("a word was written while the FIFO held %0d", words))
  a_no_read_when_empty: assert property (@(posedge rclk) disable iff (!rrst_n)
                                         r_valid && r_ready |-> words != '0)
    else `HOSTLINK_SVA_ERR("a word was read while the FIFO was empty")

  a_wptr_one_bit: assert property (@(posedge wclk) disable iff (!wrst_n)
                                   $countones(wgray ^ $past(wgray)) <= 1)
    else `HOSTLINK_SVA_ERR($sformatf("the write pointer crossing to the read clock changed %0d bits at once",
                                     $countones(wgray ^ $past(wgray))))
  a_rptr_one_bit: assert property (@(posedge rclk) disable iff (!rrst_n)
                                   $countones(rgray ^ $past(rgray)) <= 1)
    else `HOSTLINK_SVA_ERR($sformatf("the read pointer crossing to the write clock changed %0d bits at once",
                                     $countones(rgray ^ $past(rgray))))

  a_w_stable: assert property (@(posedge wclk) disable iff (!wrst_n)
                               w_valid && !w_ready |=> w_valid && $stable(w_data))
    else `HOSTLINK_SVA_ERR("a word offered to the FIFO was withdrawn or changed before it was taken")
  a_r_stable: assert property (@(posedge rclk) disable iff (!rrst_n)
                               r_valid && !r_ready |=> r_valid && $stable(r_data))
    else `HOSTLINK_SVA_ERR("a word the FIFO offered was withdrawn or changed before it was taken")

  c_full:  cover property (@(posedge wclk) disable iff (!wrst_n) w_valid && !w_ready);
  c_empty: cover property (@(posedge rclk) disable iff (!rrst_n) r_ready && !r_valid);
endmodule

module hostlink_exec_sva
`ifdef LANESIM_UVM
  import uvm_pkg::*;
`endif
(
  input logic clk,
  input logic rst_n,
  input logic load_we,
  input logic row_we,
  input logic row_re,
  input logic start,
  input logic busy
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  a_idle_cluster_only: assert property (@(posedge clk) disable iff (!rst_n)
                                        load_we || row_we || row_re || start |-> !busy)
    else `HOSTLINK_SVA_ERR("the executor touched the cluster while it was busy")
  a_one_action: assert property (@(posedge clk) disable iff (!rst_n)
                                 $onehot0({load_we, row_we, row_re, start}))
    else `HOSTLINK_SVA_ERR("more than one of load_we, row_we, row_re, start in one clock")
endmodule

bind hostlink_fifo hostlink_fifo_sva #(.WIDTH(WIDTH), .DEPTH(DEPTH)) u_sva (.*);
bind hostlink_exec hostlink_exec_sva u_sva (.*);
