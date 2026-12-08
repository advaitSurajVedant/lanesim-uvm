// tb_hostlink_regs_top: hostlink_regs in front of hostlink under the UVM environment of the
// register front-end level, the cluster model behind.
//
//   make sim-regs TEST=hostlink_regs_wait_test SEED=3         make regress-regs
//
// Clocks and the reset input as in tb_hostlink_top (+HOST_NS, +CLUSTER_NS, +PHASE_NS). This top
// plays the top level for hostlink_regs: it releases hostlink_regs' reset in step with host_clk
// (hostlink_reset), wires the bus to the bus agent and the cmd and rsp ports to hostlink. The
// link level's monitors watch those wires through hostlink_if.
//
// Build with +define+HOSTLINK_BUG='b10000000000000 (any mask of hostlink_pkg's BUG_* bits) to
// plant bugs in both modules (`make mutants`): the tests must then fail. hostlink_regs gets
// SIZES = TB_SIZES (hostlink_regs_uvm_pkg), so its read is checked.
`ifndef HOSTLINK_BUG
  `define HOSTLINK_BUG '0
`endif

module tb_hostlink_regs_top;
  import uvm_pkg::*;
  import hostlink_pkg::*;
  import hostlink_uvm_pkg::*;
  import hostlink_regs_uvm_pkg::*;
  import hostlink_regs_tests_pkg::*;

  hostlink_if      hif ();
  hostlink_regs_if bif ();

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

  assign bif.host_clk = hif.host_clk;

  // the top level's job: hostlink_regs' reset, released in step with host_clk
  hostlink_reset u_regs_rst (.clk(hif.host_clk), .rst_n(hif.rst_n), .rst_n_sync(bif.rst_n));

  hostlink_regs #(.SIZES(TB_SIZES), .BUG(`HOSTLINK_BUG)) regs (
    .host_clk(hif.host_clk), .rst_n(bif.rst_n),
    .bus_valid(bif.bus_valid), .bus_ready(bif.bus_ready), .bus_addr(bif.bus_addr),
    .bus_wdata(bif.bus_wdata), .bus_wstrb(bif.bus_wstrb), .bus_rdata(bif.bus_rdata),
    .cmd_valid(hif.cmd_valid), .cmd_ready(hif.cmd_ready), .cmd(hif.cmd),
    .rsp_valid(hif.rsp_valid), .rsp_ready(hif.rsp_ready), .rsp(hif.rsp)
  );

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

  // probes for the link level's coverage, as in tb_hostlink_top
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
    hostlink_regs_cfg        cfg      = new("cfg");
    hostlink_skip_name_check no_check = new();
    uvm_coreservice_t::get().set_component_visitor(no_check);
    cfg.vif  = hif;
    cfg.bvif = bif;
    uvm_config_db #(hostlink_cfg)::set(null, "*", "cfg", cfg);
    run_test();
  end
endmodule
