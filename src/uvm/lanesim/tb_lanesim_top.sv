// tb_lanesim_top: the whole machine, lanesim, with the firmware in its RAM, and the UVM test that
// streams images into it and judges the ends on its pins.
//
//   make ls-sim LS_TEST=ls_again_test SEED=3          make ls-regress
//
// Two clocks: +HOST_NS=10 +CLUSTER_NS=7.3 +PHASE_NS=1.1 (ns); the cluster clock starts PHASE_NS
// after the host clock. rst_n is low until a sequence releases it. The firmware, +FW (default
// build/fw/lanesim_fw.hex, from `make fw`), is read into the cpu's RAM once, at time 0: a reset
// does not reload it, as in the machine.
//
// The interfaces: lanesim_if has the pins; cpu_if carries img_* for the cpu's stream agent (its
// rst_n is the cpu's own reset, from inside lanesim); hostlink_if shows the wires between
// hostlink_regs and the hostlink, for the hostlink's passive monitors. Probes only: nothing in
// the testbench drives a wire inside lanesim.
//
// Build with +define+LANESIM_TILES=3 for 3 tiles, and +define+LANESIM_BUGS=9'b000100000 (any mask
// of system_pkg's BUG_* bits) to plant wiring bugs (`make ls-mutants`): the tests must then fail.
`include "uvm_macros.svh"

`ifndef LANESIM_TILES
  `define LANESIM_TILES 2
`endif
`ifndef LANESIM_BUGS
  `define LANESIM_BUGS 9'b000000000
`endif

module tb_lanesim_top;
  import uvm_pkg::*;
  import hostlink_uvm_pkg::hostlink_cfg, hostlink_uvm_pkg::hostlink_skip_name_check;
  import cpu_uvm_pkg::cpu_cfg;
  import lanesim_uvm_pkg::*;
  import lanesim_tests_pkg::*;

  localparam int TILES = `LANESIM_TILES;
  localparam int DEPTH = 16;              // words in each hostlink FIFO of lanesim

  lanesim_if  lif ();
  cpu_if      cif ();
  hostlink_if hif ();

  real phase_ns = 1.1;

  initial begin
    real x;
    if ($value$plusargs("HOST_NS=%f", x))    lif.host_ns    = x;
    if ($value$plusargs("CLUSTER_NS=%f", x)) lif.cluster_ns = x;
    if ($value$plusargs("PHASE_NS=%f", x))   phase_ns       = x;
    hif.host_ns     = lif.host_ns;
    hif.cluster_ns  = lif.cluster_ns;
    lif.host_clk    = 1'b0;
    lif.cluster_clk = 1'b0;
    lif.rst_n       = 1'b0;
    fork
      forever #(lif.host_ns / 2.0) lif.host_clk = ~lif.host_clk;
      begin
        #(phase_ns);
        forever #(lif.cluster_ns / 2.0) lif.cluster_clk = ~lif.cluster_clk;
      end
    join_none
  end

  lanesim #(.TILES(TILES), .DEPTH(DEPTH), .BUGS(`LANESIM_BUGS)) dut (
    .host_clk(lif.host_clk), .cluster_clk(lif.cluster_clk), .rst_n(lif.rst_n),
    .img_valid(cif.in_valid), .img_ready(cif.in_ready), .img_data(cif.in_data),
    .done(lif.done), .pass(lif.pass), .fail(lif.fail), .value(lif.value), .fault(lif.fault)
  );

  // the firmware, once
  initial begin
    string fw = "build/fw/lanesim_fw.hex";
    int    fd;
    void'($value$plusargs("FW=%s", fw));
    fd = $fopen(fw, "r");
    if (fd == 0) `uvm_fatal("NOFW", $sformatf("%s not found: run `make fw` first", fw))
    $fclose(fd);
    $readmemh(fw, dut.u_cpu.u_ram.mem);
  end

  // cpu_if: the input stream and the cpu's side of things, for the stream agent
  assign cif.clk       = lif.host_clk;
  assign cif.rst_n     = dut.host_rst_n;
  assign cif.done      = lif.done;
  assign cif.pass      = lif.pass;
  assign cif.fail      = lif.fail;
  assign cif.value     = lif.value;
  assign cif.fault     = lif.fault;
  assign cif.bus_valid = dut.bus_valid;
  assign cif.bus_ready = dut.cpu_bus_ready;
  assign cif.bus_addr  = dut.bus_addr;
  assign cif.bus_wdata = dut.bus_wdata;
  assign cif.bus_wstrb = dut.bus_wstrb;
  assign cif.bus_rdata = dut.bus_rdata;

  // hostlink_if: the host side of the hostlink inside lanesim, and the FIFO levels
  assign hif.host_clk    = lif.host_clk;
  assign hif.cluster_clk = lif.cluster_clk;
  assign hif.rst_n       = lif.rst_n;
  assign hif.cmd_valid   = dut.cmd_valid;
  assign hif.cmd_ready   = dut.cmd_ready;
  assign hif.cmd         = dut.cmd;
  assign hif.rsp_valid   = dut.rsp_valid;
  assign hif.rsp_ready   = dut.rsp_ready;
  assign hif.rsp         = dut.rsp;
  assign hif.cmdq_words  = (int'(dut.u_system.u_link.u_cmdq.wbin) - int'(dut.u_system.u_link.u_cmdq.rbin)) & (2 * DEPTH - 1);
  assign hif.rspq_words  = (int'(dut.u_system.u_link.u_rspq.wbin) - int'(dut.u_system.u_link.u_rspq.rbin)) & (2 * DEPTH - 1);

  initial begin
    lanesim_cfg              cfg      = new("cfg");
    cpu_cfg                  ccfg     = new("ccfg");
    hostlink_cfg             hcfg     = new("hcfg");
    hostlink_skip_name_check no_check = new();
    uvm_coreservice_t::get().set_component_visitor(no_check);
    cfg.vif   = lif;
    cfg.tiles = TILES;
    ccfg.vif  = cif;
    hcfg.vif  = hif;
    hcfg.tiles = TILES;
    uvm_config_db #(lanesim_cfg)::set(null, "*", "cfg", cfg);
    uvm_config_db #(cpu_cfg)::set(null, "*", "cfg", ccfg);
    uvm_config_db #(hostlink_cfg)::set(null, "*", "cfg", hcfg);
    run_test();
  end
endmodule
