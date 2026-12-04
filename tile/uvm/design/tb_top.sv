// tb_top: the tile, 64 reference copies of the design, and the UVM test that drives both.
//
//   make sim TEST=acc_mixed_test        (DESIGN=acc, TILE=v1 by default)
//   make regress TILE=v0                the same tests on the v0 reference tile
//   make regress TILE=v2                on v2, with the design compiled by lsc --banks 4
//
// The design-specific parts come from the compiler (design_map_pkg, ref_lanes) and from the
// design's tests package, named by TESTS_PKG_NAME (set by the Makefile from design.mk).
// V1_BYPASS sets which of v1's bypass paths exist (3 bits, default all). `make regress
// V1_BYPASS=0` runs the design tests on a v1 with no bypass at all, which is safe only for
// programs compiled with lsc --latency 4 or that already keep that distance.
`ifndef V1_BYPASS
  `define V1_BYPASS 3'b111
`endif

`ifndef TESTS_PKG_NAME
  `define TESTS_PKG_NAME acc_tests_pkg
`endif

module tb_top;
  import uvm_pkg::*;
  import lanesim_pkg::*;
  import design_map_pkg::*;
  import lanes_uvm_pkg::*;
  import `TESTS_PKG_NAME::*;

  localparam int LANES = DEFAULT_LANES;

  logic clk;
  initial clk = 1'b0;
  always #5 clk = ~clk;

  lanesim_if   t (.clk(clk));
  ref_lanes_if r (.clk(clk));

  initial begin
    t.rst_n = 1'b0;
    repeat (4) @(negedge clk);
    t.rst_n = 1'b1;
  end

  // The tile under test, running the compiled design in 64 lanes
`ifdef LANESIM_TILE_V0
  lanesim_tile_v0_sync #(.LANES(LANES)) dut (
`elsif LANESIM_TILE_V2
  lanesim_tile_v2 #(.LANES(LANES)) dut (
`else
  lanesim_tile_v1 #(.LANES(LANES), .BYPASS(`V1_BYPASS)) dut (
`endif
    .clk        (clk),
    .rst_n      (t.rst_n),
    .cfg_ff_base(AW'(FF_BASE)),
    .prog_we    (t.prog_we),
    .prog_addr  (t.prog_addr),
    .prog_wdata (t.prog_wdata),
    .row_we     (t.row_we),
    .row_re     (t.row_re),
    .row_addr   (t.row_addr),
    .row_wdata  (t.row_wdata),
    .row_rdata  (t.row_rdata),
    .row_rvalid (t.row_rvalid),
    .start      (t.start),
    .busy       (t.busy),
    .done       (t.done),
    .error      (t.error),
    .cycles     (t.cycles)
  );

  // The reference: the same RTL, 64 copies, one per lane, in this simulator
  ref_lanes #(.LANES(LANES)) refs (
    .clk    (r.ref_clk),
    .in_vec (r.in_vec),
    .out_vec(r.out_vec)
  );

  initial begin
    lanes_cfg       cfg = new("cfg");
    skip_name_check no_check = new();
    string          prog;
    uvm_coreservice_t::get().set_component_visitor(no_check);
    cfg.tile_vif = t;
    cfg.ref_vif  = r;
    if ($value$plusargs("PROG=%s", prog)) cfg.prog_file = prog;
    uvm_config_db #(lanes_cfg)::set(null, "*", "cfg", cfg);
    run_test();
  end
endmodule
