// tb_hostlink_top: the hostlink under its UVM environment.
//
//   make sim TEST=hostlink_ratio_test SEED=3         make regress
//
// Two clocks, each with its own period, and the cluster clock starts PHASE_NS after the host
// clock: +HOST_NS=10 +CLUSTER_NS=13.7 +PHASE_NS=2.9 (ns). A sequence may change the periods
// between phases. rst_n is low for the first 5 periods of the slower clock.
//
// Build with +define+HOSTLINK_BUG=13'b0000000000010 (any mask of hostlink_pkg's BUG_* bits) to plant
// bugs (`make mutants`): the tests must then fail.
`ifndef HOSTLINK_BUG
  `define HOSTLINK_BUG 13'b0000000000000
`endif

module tb_hostlink_top;
  import uvm_pkg::*;
  import hostlink_pkg::*;
  import hostlink_uvm_pkg::*;
  import hostlink_tests_pkg::*;

  hostlink_if hif ();

  real phase_ns = 0.0;

  initial begin
    real x;
    if ($value$plusargs("HOST_NS=%f", x))    hif.host_ns    = x;
    if ($value$plusargs("CLUSTER_NS=%f", x)) hif.cluster_ns = x;
    if ($value$plusargs("PHASE_NS=%f", x))   phase_ns       = x;
    hif.host_clk    = 1'b0;
    hif.cluster_clk = 1'b0;
    hif.rst_n       = 1'b0;
    fork
      forever #(hif.host_ns / 2.0) hif.host_clk = ~hif.host_clk;
      begin
        #(phase_ns);
        forever #(hif.cluster_ns / 2.0) hif.cluster_clk = ~hif.cluster_clk;
      end
      begin
        #(5.0 * (hif.host_ns > hif.cluster_ns ? hif.host_ns : hif.cluster_ns) + 0.1);
        hif.rst_n = 1'b1;
      end
    join
  end

  hostlink #(.BUG(`HOSTLINK_BUG)) dut (
    .host_clk(hif.host_clk), .cluster_clk(hif.cluster_clk), .rst_n(hif.rst_n),
    .cmd_valid(hif.cmd_valid), .cmd_ready(hif.cmd_ready), .cmd(hif.cmd),
    .rsp_valid(hif.rsp_valid), .rsp_ready(hif.rsp_ready), .rsp(hif.rsp),
    .load_we(hif.load_we), .load_sel(hif.load_sel), .load_tile(hif.load_tile),
    .load_addr(hif.load_addr), .load_wdata(hif.load_wdata),
    .row_we(hif.row_we), .row_re(hif.row_re), .row_tile(hif.row_tile), .row_addr(hif.row_addr),
    .row_wdata(hif.row_wdata), .row_rdata(hif.row_rdata), .row_rvalid(hif.row_rvalid),
    .start(hif.start), .busy(hif.busy), .done(hif.done), .error(hif.error), .cycles(hif.cycles)
  );

  // probes for coverage: words in each FIFO, from its two binary pointers; results in the return
  // buffer; a RUN or a LOAD in the executor's head register held back by a barrier
  assign hif.cmdq_words = (int'(dut.u_cmdq.wbin) - int'(dut.u_cmdq.rbin)) & (2 * DEPTH - 1);
  assign hif.rspq_words = (int'(dut.u_rspq.wbin) - int'(dut.u_rspq.rbin)) & (2 * DEPTH - 1);
  assign hif.rb_words   = (int'(dut.u_rbuf.wptr) - int'(dut.u_rbuf.rptr)) & (2 * RB_DEPTH - 1);
  wire exec_head_ready  = dut.u_exec.head_v && dut.u_exec.state == 2'd0 && dut.u_exec.boot == '0 &&
                          !hif.busy;
  assign hif.run_wait_read   = exec_head_ready && dut.u_exec.head.op == CMD_RUN &&
                               dut.u_exec.rd_cnt != '0;
  assign hif.load_wait_read  = exec_head_ready && dut.u_exec.head.op == CMD_LOAD &&
                               dut.u_exec.rd_cnt != '0;
  assign hif.load_wait_write = exec_head_ready && dut.u_exec.head.op == CMD_LOAD &&
                               dut.u_exec.rd_cnt == '0 && dut.u_exec.wr_quiet != '0;

  initial begin
    hostlink_cfg             cfg      = new("cfg");
    hostlink_skip_name_check no_check = new();
    uvm_coreservice_t::get().set_component_visitor(no_check);
    cfg.vif = hif;
    uvm_config_db #(hostlink_cfg)::set(null, "*", "cfg", cfg);
    run_test();
  end
endmodule
