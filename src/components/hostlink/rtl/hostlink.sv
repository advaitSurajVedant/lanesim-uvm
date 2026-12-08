// hostlink: lets a host on its own clock queue work for the cluster and collect the results.
//
// src/components/hostlink/README.md is the specification: the command format, the ports and the reset. This
// file only connects the blocks; each module's header says what it does.
//
//   block       module           clock          does
//   ----------  ---------------  -------------  ----------------------------------------------
//   u_host_rst  hostlink_reset   host           rst_n, released in step with host_clk
//   u_clu_rst   hostlink_reset   cluster        rst_n, released in step with cluster_clk
//   u_cmdq      hostlink_fifo    host, cluster  commands, host to cluster, DEPTH deep
//   u_exec      hostlink_exec    cluster        commands in order on the cluster's ports, READs in
//                                               flight, RUN with a count
//   u_rbuf      hostlink_rbuf    cluster        return buffer: results, RB_DEPTH deep, in reserved slots
//   u_rspq      hostlink_fifo    cluster, host  results, cluster to host, DEPTH deep
module hostlink
  import hostlink_pkg::*;
#(
  parameter int                DEPTH   = 16,   // words in each FIFO, a power of two
  parameter int                ROW_LAT = 5,    // clocks from row_re to row_rvalid in the cluster
  parameter logic [N_BUGS-1:0] BUG     = '0    // planted bugs, one bit each (hostlink_pkg); 0 = none
) (
  input  logic                host_clk,
  input  logic                cluster_clk,
  input  logic                rst_n,           // one reset for both sides, asynchronous

  // host side (host_clk)
  input  logic                cmd_valid,
  output logic                cmd_ready,
  input  cmd_t                cmd,
  output logic                rsp_valid,
  input  logic                rsp_ready,
  output logic [RSP_W-1:0]    rsp,

  // cluster side (cluster_clk): load port
  output logic                load_we,
  output logic [KIND_W-1:0]   load_sel,
  output logic [TILE_W-1:0]   load_tile,
  output logic [LADDR_W-1:0]  load_addr,
  output logic [DATA_W-1:0]   load_wdata,

  // cluster side: row port
  output logic                row_we,
  output logic                row_re,
  output logic [TILE_W-1:0]   row_tile,
  output logic [ROWF_W-1:0]   row_addr,
  output logic [ROW_W-1:0]    row_wdata,
  input  logic [ROW_W-1:0]    row_rdata,
  input  logic                row_rvalid,

  // cluster side: run control and status
  output logic                start,
  input  logic                busy,
  input  logic                done,
  input  logic                error,
  input  logic [31:0]         cycles
);

  // hostlink_reset
  logic             host_rst_n, cluster_rst_n;

  // command FIFO (u_cmdq) and executor (u_exec)
  logic             cmdq_valid;
  cmd_t             cmdq_data;
  logic             exec_cmd_ready;
  logic             exec_rb_valid;
  logic [RSP_W-1:0] exec_rb_data;

  // return buffer (u_rbuf)
  logic             rbuf_pop;
  logic             rbuf_valid;
  logic [RSP_W-1:0] rbuf_data;

  // result FIFO (u_rspq)
  logic             rspq_ready;

  hostlink_reset u_host_rst (.clk(host_clk),    .rst_n, .rst_n_sync(host_rst_n));
  hostlink_reset u_clu_rst  (.clk(cluster_clk), .rst_n, .rst_n_sync(cluster_rst_n));

  hostlink_fifo #(.WIDTH(CMD_W), .DEPTH(DEPTH), .BUG(BUG)) u_cmdq (
    .wclk(host_clk),    .wrst_n(host_rst_n),
    .w_valid(cmd_valid), .w_ready(cmd_ready), .w_data(cmd),
    .rclk(cluster_clk), .rrst_n(cluster_rst_n),
    .r_valid(cmdq_valid), .r_ready(exec_cmd_ready), .r_data(cmdq_data)
  );

  hostlink_exec #(.ROW_LAT(ROW_LAT), .BUG(BUG)) u_exec (
    .clk(cluster_clk), .rst_n(cluster_rst_n),
    .cmdq_valid, .exec_cmd_ready, .cmdq_data,
    .exec_rb_valid, .exec_rb_data, .rbuf_pop,
    .load_we, .load_sel, .load_tile, .load_addr, .load_wdata,
    .row_we, .row_re, .row_tile, .row_addr, .row_wdata, .row_rdata, .row_rvalid,
    .start, .busy, .done, .error, .cycles
  );

  hostlink_rbuf #(.BUG(BUG)) u_rbuf (
    .clk(cluster_clk), .rst_n(cluster_rst_n),
    .exec_rb_valid, .exec_rb_data, .rbuf_pop,
    .rbuf_valid, .rspq_ready, .rbuf_data
  );

  hostlink_fifo #(.WIDTH(RSP_W), .DEPTH(DEPTH), .BUG(BUG)) u_rspq (
    .wclk(cluster_clk), .wrst_n(cluster_rst_n),
    .w_valid(rbuf_valid), .w_ready(rspq_ready), .w_data(rbuf_data),
    .rclk(host_clk),    .rrst_n(host_rst_n),
    .r_valid(rsp_valid), .r_ready(rsp_ready), .r_data(rsp)
  );

endmodule
