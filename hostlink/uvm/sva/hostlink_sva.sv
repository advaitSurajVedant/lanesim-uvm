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
//     a_no_start_reading       no start while a READ is in flight
//     a_slots                  reserved slots never above RB_DEPTH
//     a_load_quiet             no load_we within ROW_LAT clocks after a row_we or row_re
//     a_boot                   nothing driven in the first ROW_LAT + 1 clocks after reset
//     a_run_starts             a RUN of N causes at most N starts
//     a_read_rate              a READ in the head register with busy low, no RUN in progress,
//                              a free slot and the boot window over: row_re on the next clock
//   hostlink_rbuf_sva, in the return buffer (cluster clock)
//     a_rb_no_write_full       written only while it holds fewer than RB_DEPTH results
//     a_rb_no_read_empty       a result leaves only while one is held
//     a_rb_room                a result leaves only into a result FIFO with room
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
  import hostlink_pkg::*;
#(
  parameter int ROW_LAT = 5
) (
  input logic       clk,
  input logic       rst_n,
  input logic       load_we,
  input logic       row_we,
  input logic       row_re,
  input logic       start,
  input logic       busy,
  input logic [1:0] state,       // 0 = IDLE
  input logic [3:0] rd_cnt,
  input logic [3:0] used,
  input logic [2:0] boot,
  input logic       head_v,
  input cmd_t       head,
  input logic       take_run
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  logic [ROW_LAT-1:0] row_hist;    // row_hist[i]: row_we or row_re i + 1 clocks ago
  int unsigned        since_rst;   // clocks since the reset was released, up to ROW_LAT + 2
  logic [31:0]        run_n;       // N of the RUN in progress
  logic [32:0]        run_starts;  // starts it has caused

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      row_hist   <= '0;
      since_rst  <= 0;
      run_n      <= '0;
      run_starts <= '0;
    end else begin
      row_hist  <= {row_hist[ROW_LAT-2:0], row_we || row_re};
      if (since_rst <= ROW_LAT + 1) since_rst <= since_rst + 1;
      if (take_run) begin
        run_n      <= head.data[31:0];
        run_starts <= '0;
      end else if (start) begin
        run_starts <= run_starts + 1;
      end
    end
  end

  a_idle_cluster_only: assert property (@(posedge clk) disable iff (!rst_n)
                                        load_we || row_we || row_re || start |-> !busy)
    else `HOSTLINK_SVA_ERR("the executor touched the cluster while it was busy")
  a_one_action: assert property (@(posedge clk) disable iff (!rst_n)
                                 $onehot0({load_we, row_we, row_re, start}))
    else `HOSTLINK_SVA_ERR("more than one of load_we, row_we, row_re, start in one clock")
  a_no_start_reading: assert property (@(posedge clk) disable iff (!rst_n)
                                       start |-> rd_cnt == '0)
    else `HOSTLINK_SVA_ERR($sformatf("start while %0d READ(s) were in flight", rd_cnt))
  a_slots: assert property (@(posedge clk) disable iff (!rst_n) used <= 4'(RB_DEPTH))
    else `HOSTLINK_SVA_ERR($sformatf("%0d slots of the return buffer reserved", used))
  a_load_quiet: assert property (@(posedge clk) disable iff (!rst_n)
                                 load_we |-> row_hist == '0)
    else `HOSTLINK_SVA_ERR($sformatf("a LOAD within %0d clocks of a row access", ROW_LAT))
  a_boot: assert property (@(posedge clk) disable iff (!rst_n)
                           since_rst <= ROW_LAT + 1 |-> !(load_we || row_we || row_re || start))
    else `HOSTLINK_SVA_ERR($sformatf("the executor drove the cluster %0d clocks after reset", since_rst))
  a_run_starts: assert property (@(posedge clk) disable iff (!rst_n)
                                 start |-> run_starts < 33'(run_n))
    else `HOSTLINK_SVA_ERR($sformatf("start number %0d of a RUN of %0d", run_starts + 1, run_n))
  a_read_rate: assert property (@(posedge clk) disable iff (!rst_n)
                                head_v && head.op == CMD_READ && state == 2'd0 && boot == '0 && !busy &&
                                used < 4'(RB_DEPTH) |=> row_re)
    else `HOSTLINK_SVA_ERR("a READ that could go was not issued on the next clock")
endmodule

module hostlink_rbuf_sva
`ifdef LANESIM_UVM
  import uvm_pkg::*;
`endif
  import hostlink_pkg::*;
(
  input logic       clk,
  input logic       rst_n,
  input logic       exec_rb_valid,
  input logic       rbuf_pop,
  input logic       rspq_ready,
  input logic [3:0] wptr,
  input logic [3:0] rptr
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  logic [3:0] words;
  assign words = wptr - rptr;

  a_rb_no_write_full: assert property (@(posedge clk) disable iff (!rst_n)
                                       exec_rb_valid |-> words < 4'(RB_DEPTH))
    else `HOSTLINK_SVA_ERR($sformatf("a result was written into the return buffer while it held %0d", words))
  a_rb_no_read_empty: assert property (@(posedge clk) disable iff (!rst_n)
                                       rbuf_pop |-> words != '0)
    else `HOSTLINK_SVA_ERR("a result left the return buffer while it was empty")
  a_rb_room: assert property (@(posedge clk) disable iff (!rst_n)
                              rbuf_pop |-> rspq_ready)
    else `HOSTLINK_SVA_ERR("a result left the return buffer for a full result FIFO")
endmodule

bind hostlink_fifo hostlink_fifo_sva #(.WIDTH(WIDTH), .DEPTH(DEPTH)) u_sva (.*);
bind hostlink_exec hostlink_exec_sva #(.ROW_LAT(ROW_LAT)) u_sva (
  .clk, .rst_n, .load_we, .row_we, .row_re, .start, .busy, .state, .rd_cnt, .used, .boot,
  .head_v, .head, .take_run
);
bind hostlink_rbuf hostlink_rbuf_sva u_sva (
  .clk, .rst_n, .exec_rb_valid, .rbuf_pop, .rspq_ready, .wptr, .rptr
);
