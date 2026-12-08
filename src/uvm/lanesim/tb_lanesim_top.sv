// tb_lanesim_top: the whole machine, lanesim, with the firmware in its RAM; beside it REF_COPIES
// fresh copies of the build's design (ref_lanes.sv, 64 lanes each); and the UVM test that
// streams images into lanesim and judges it against the copies (src/uvm/README.md, Machine).
//
//   make ls-sim LS_TEST=ls_run_test SEED=3       make ls-regress
//
// One build per design: the Makefile compiles the design's cluster_map_pkg.sv, ref_lanes.sv and
// RTL with +define+LANESIM_DESIGN="acc2" and +define+LANESIM_TILES=<the design's tile count>.
//
// Two clocks: +HOST_NS=10 +CLUSTER_NS=7.3 +PHASE_NS=1.1 (ns); the cluster clock starts PHASE_NS
// after the host clock. rst_n is low until a sequence releases it. The firmware, +FW (default
// build/fw/lanesim_fw.hex, from `make fw`), is read into the cpu's RAM once, at time 0: a reset
// does not reload it, as in the machine.
//
// The interfaces: lanesim_if has the pins; cpu_if carries img_* for the cpu's stream agent (its
// rst_n is the cpu's own reset, from inside lanesim); hostlink_if shows the wires between
// hostlink_regs and the hostlink, for the hostlink's passive monitors; lanesim_probe_if the
// cluster's start and done for the cycle monitor, and every tile's error for the pin monitor; lanesim_ref_if one reference copy each. The
// backdoor objects (g_tile_probe, g_cluster_probe) read memories through the hierarchy. Probes
// only: nothing in the testbench drives a wire inside lanesim.
//
// A Verilator instance cannot be put back to its start, so every compared run takes a fresh copy:
// +define+LANESIM_REF_COPIES=n (default 4). The copies start as Verilator's defaults leave them:
// every variable 0 (--x-initial unique at build time, +verilator+rand+reset+0 at run time, both
// the defaults).
//
// Build with +define+LANESIM_BUGS=10'b0000100000 (any mask of system_pkg's BUG_* bits) to plant
// wiring bugs (`make ls-mutants`): the tests must then fail.
`include "uvm_macros.svh"

`ifndef LANESIM_TILES
  `define LANESIM_TILES 2
`endif
`ifndef LANESIM_DESIGN
  `define LANESIM_DESIGN "acc2"
`endif
`ifndef LANESIM_BUGS
  `define LANESIM_BUGS 10'b0000000000
`endif
`ifndef LANESIM_REF_COPIES
  `define LANESIM_REF_COPIES 4
`endif

module tb_lanesim_top;
  import uvm_pkg::*;
  import hostlink_uvm_pkg::hostlink_cfg, hostlink_uvm_pkg::hostlink_skip_name_check;
  import cpu_uvm_pkg::cpu_cfg;
  import lanesim_uvm_pkg::*;
  import lanesim_tests_pkg::*;

  localparam int TILES      = `LANESIM_TILES;
  localparam int REF_COPIES = `LANESIM_REF_COPIES;
  localparam int DEPTH      = 16;         // words in each hostlink FIFO of lanesim

  initial if (TILES != cluster_map_pkg::TILES)
    $fatal(1, "tb_lanesim_top: LANESIM_TILES = %0d, the design %s is split over %0d tiles",
           TILES, `LANESIM_DESIGN, cluster_map_pkg::TILES);

  lanesim_if       lif ();
  cpu_if           cif ();
  hostlink_if      hif ();
  lanesim_probe_if pif ();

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

  // lanesim_probe_if: the cluster's start and done (done before the planted bug of BUGS bit 2),
  // every tile's error (before the planted bug of BUGS bit 9)
  assign pif.cluster_clk = lif.cluster_clk;
  assign pif.rst_n       = lif.rst_n;
  assign pif.start       = dut.u_system.start;
  assign pif.done        = dut.u_system.done;
  for (genvar k = 0; k < cluster_pkg::MAX_TILES; k++) begin : g_tile_error
    if (k < TILES) begin : g_tile
      assign pif.tile_error[k] = dut.u_system.u_cluster.tile_error[k];
    end else begin : g_none
      assign pif.tile_error[k] = 1'b0;
    end
  end

  // ---- Backdoor objects: a class per tile and one for the cluster, with the paths in them -------
  lanesim_probe_tile    tile_probes [TILES];
  lanesim_probe_cluster cluster_probe;
  int                   n_probes = 0;

  for (genvar k = 0; k < TILES; k++) begin : g_tile_probe
    class tile_probe extends lanesim_probe_tile;
      function logic [tile_pkg::IW-1:0] prog(int unsigned i);
        return dut.u_system.u_cluster.g_tile[k].u_tile.u_fetch.u_prog.mem[i];
      endfunction
      // the tile's rule: memory bank phys[2:1], offset {phys[9:3], phys[0]} (tile_pkg)
      function logic [63:0] row(int unsigned phys);
        int unsigned off = ((phys >> 3) << 1) | (phys & 1);
        case ((phys >> 1) & 3)
          0:       return dut.u_system.u_cluster.g_tile[k].u_tile.u_state.g_bank[0].u_bank.mem[off];
          1:       return dut.u_system.u_cluster.g_tile[k].u_tile.u_state.g_bank[1].u_bank.mem[off];
          2:       return dut.u_system.u_cluster.g_tile[k].u_tile.u_state.g_bank[2].u_bank.mem[off];
          default: return dut.u_system.u_cluster.g_tile[k].u_tile.u_state.g_bank[3].u_bank.mem[off];
        endcase
      endfunction
      function logic [tile_pkg::AW-1:0] ff_base();
        return dut.u_system.u_cluster.g_tile[k].u_tile.cfg_ff_base;
      endfunction
    endclass
    initial begin
      tile_probe p = new();
      tile_probes[k] = p;
      n_probes++;
    end
  end

  if (1) begin : g_cluster_probe
    class xchg_probe extends lanesim_probe_cluster;
      function logic [cluster_pkg::XW-1:0] xchg(int unsigned i);
        return dut.u_system.u_cluster.u_cluster.u_xchg.u_table.mem[i];
      endfunction
      function logic [cluster_pkg::XLW-1:0] xchg_len();
        return dut.u_system.u_cluster.u_cluster.u_xchg.len;
      endfunction
    endclass
    initial begin
      xchg_probe p = new();
      cluster_probe = p;
      n_probes++;
    end
  end

  // ---- The reference: REF_COPIES fresh copies of the design, 64 lanes each ---------------------
  virtual lanesim_ref_if ref_vifs [REF_COPIES];

  for (genvar c = 0; c < REF_COPIES; c++) begin : g_ref
    lanesim_ref_if rif ();
    ref_lanes #(.LANES(64)) u_ref (.clk(rif.clk), .in_vec(rif.in_vec), .out_vec(rif.out_vec));
    for (genvar l = 0; l < 64; l++) begin : g_lane
      assign rif.ff_vec[l] = u_ref.ff_vec[l];
    end
    initial begin
      ref_vifs[c] = rif;
      n_probes++;
    end
  end

  initial begin
    lanesim_cfg              cfg      = new("cfg");
    cpu_cfg                  ccfg     = new("ccfg");
    hostlink_cfg             hcfg     = new("hcfg");
    hostlink_skip_name_check no_check = new();
    wait (n_probes == TILES + 1 + REF_COPIES);
    uvm_coreservice_t::get().set_component_visitor(no_check);
    cfg.vif    = lif;
    cfg.pvif   = pif;
    cfg.tiles  = TILES;
    cfg.dname  = `LANESIM_DESIGN;
    foreach (tile_probes[k]) cfg.tile_probe.push_back(tile_probes[k]);
    cfg.cluster_probe = cluster_probe;
    foreach (ref_vifs[c]) cfg.ref_vif.push_back(ref_vifs[c]);
    ccfg.vif   = cif;
    hcfg.vif   = hif;
    hcfg.tiles = TILES;
    uvm_config_db #(lanesim_cfg)::set(null, "*", "cfg", cfg);
    uvm_config_db #(cpu_cfg)::set(null, "*", "cfg", ccfg);
    uvm_config_db #(hostlink_cfg)::set(null, "*", "cfg", hcfg);
    run_test();
  end
endmodule
