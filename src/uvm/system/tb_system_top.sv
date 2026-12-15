// tb_system_top: the system (the hostlink and system_cluster, the cluster with its real tiles)
// running a split design, 64 reference copies of the design, and the UVM test that drives both.
//
//   make sim TEST=sys_ratio_test SEED=3           make sys-regress
//
// Two clocks, each with its own period, and the cluster clock starts PHASE_NS after the host
// clock: +HOST_NS=10 +CLUSTER_NS=13.7 +PHASE_NS=2.9 (ns), as in the hostlink's testbench. A
// sequence may change the periods after a drain. rst_n is low for the first 5 periods of the
// slower clock.
//
// The hostlink_if's cluster side is not driven by the testbench: it shows the boundary between
// the hostlink and the cluster, as the cluster's ports see it, for the monitors. Its probes are
// the hostlink's FIFO levels and barrier waits, for coverage only. system_probe_if shows every
// tile's error inside system_cluster, for the tile-error monitor.
//
// Build with +define+SYSTEM_BUGS=10'b0000000001 (any mask of system_pkg's BUG_* bits) to plant wiring
// bugs (`make mutants`): the tests must then fail.
`ifndef SYSTEM_BUGS
  `define SYSTEM_BUGS 10'b0000000000
`endif

module tb_system_top;
  import uvm_pkg::*;
  import tile_pkg::*;
  import hostlink_pkg::*;
  import hostlink_uvm_pkg::*;
  import cluster_map_pkg::*;
  import system_uvm_pkg::*;
  import system_tests_pkg::*;

  hostlink_if     hif ();
  ref_lanes_if    r (.clk(hif.host_clk));
  system_probe_if pif ();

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
    join_none
  end

  system #(.TILES(TILES), .BUGS(`SYSTEM_BUGS)) dut (
    .host_clk(hif.host_clk), .cluster_clk(hif.cluster_clk), .rst_n(hif.rst_n),
    .cmd_valid(hif.cmd_valid), .cmd_ready(hif.cmd_ready), .cmd(hif.cmd),
    .rsp_valid(hif.rsp_valid), .rsp_ready(hif.rsp_ready), .rsp(hif.rsp)
  );

  // the boundary, as the cluster's ports see it
  assign hif.load_we    = dut.load_we;
  assign hif.load_sel   = dut.clu_load_sel;
  assign hif.load_tile  = dut.load_tile;
  assign hif.load_addr  = dut.load_addr;
  assign hif.load_wdata = dut.load_wdata;
  assign hif.row_we     = dut.row_we;
  assign hif.row_re     = dut.row_re;
  assign hif.row_tile   = dut.clu_row_tile;
  assign hif.row_addr   = dut.row_addr;
  assign hif.row_wdata  = dut.row_wdata;
  assign hif.row_rdata  = dut.row_rdata;
  assign hif.row_rvalid = dut.row_rvalid;
  assign hif.start      = dut.start;
  assign hif.busy       = dut.busy;
  assign hif.done       = dut.done;
  assign hif.error      = dut.error;
  assign hif.cycles     = dut.cycles;

  // every tile's error, as the tile drives it, for the tile-error monitor
  for (genvar k = 0; k < cluster_pkg::MAX_TILES; k++) begin : g_tile_error
    if (k < TILES) begin : g_tile
      assign pif.tile_error[k] = dut.u_cluster.tile_error[k];
    end else begin : g_none
      assign pif.tile_error[k] = 1'b0;
    end
  end

  // probes for coverage, as in the hostlink's testbench
  assign hif.cmdq_words = (int'(dut.u_link.u_cmdq.wbin) - int'(dut.u_link.u_cmdq.rbin)) & (2 * DEPTH - 1);
  assign hif.rspq_words = (int'(dut.u_link.u_rspq.wbin) - int'(dut.u_link.u_rspq.rbin)) & (2 * DEPTH - 1);
  assign hif.rb_words   = (int'(dut.u_link.u_rbuf.wptr) - int'(dut.u_link.u_rbuf.rptr)) & (2 * RB_DEPTH - 1);
  wire exec_head_ready  = dut.u_link.u_exec.head_v && dut.u_link.u_exec.state == 2'd0 &&
                          dut.u_link.u_exec.boot == '0 && !hif.busy;
  assign hif.run_wait_read   = exec_head_ready && dut.u_link.u_exec.head.op == CMD_RUN &&
                               dut.u_link.u_exec.rd_cnt != '0;
  assign hif.load_wait_read  = exec_head_ready && dut.u_link.u_exec.head.op == CMD_LOAD &&
                               dut.u_link.u_exec.rd_cnt != '0;
  assign hif.load_wait_write = exec_head_ready && dut.u_link.u_exec.head.op == CMD_LOAD &&
                               dut.u_link.u_exec.rd_cnt == '0 && dut.u_link.u_exec.wr_quiet != '0;

  // The reference: the same RTL, 64 copies, one per lane, in this simulator
  ref_lanes #(.LANES(DEFAULT_LANES)) refs (
    .clk    (r.ref_clk),
    .in_vec (r.in_vec),
    .out_vec(r.out_vec)
  );

  initial begin
    hostlink_cfg    hcfg     = new("hcfg");
    system_cfg      scfg     = new("scfg");
    lanes_cfg       lcfg     = new("lcfg");
    skip_name_check no_check = new();
    string          prog;
    uvm_coreservice_t::get().set_component_visitor(no_check);
    hcfg.vif      = hif;
    scfg.pvif     = pif;
    lcfg.ref_vif  = r;
    lcfg.min_dist = DEFAULT_MIN_DIST;     // the cluster builds every tile with the tile's default
    if ($value$plusargs("PROG=%s", prog)) lcfg.prog_file = prog;
    uvm_config_db #(hostlink_cfg)::set(null, "*", "cfg", hcfg);
    uvm_config_db #(lanes_cfg)::set(null, "*", "cfg", lcfg);
    uvm_config_db #(system_cfg)::set(null, "*", "scfg", scfg);
    run_test();
  end
endmodule
