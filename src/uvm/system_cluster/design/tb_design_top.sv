// tb_design_top: system_cluster (the cluster and its tiles) running a split design, 64 reference
// copies of the design, and the UVM test that drives both.
//
//   make design-sim SPLIT=3 DESIGN_TEST=acc_mixed_test        make design-regress
//
// Build with +define+SYSTEM_BUGS=10'b0000001000 (any mask of system_pkg's BUG_* bits) to plant wiring
// bugs between the cluster and the tiles (`make mutants`): the tests must then fail.
// The design-specific parts come from the compiler (cluster_map_pkg, ref_lanes) and from the
// design's tests package, named by TESTS_PKG_NAME.
`ifndef TESTS_PKG_NAME
  `define TESTS_PKG_NAME design_acc_tests_pkg
`endif
`ifndef SYSTEM_BUGS
  `define SYSTEM_BUGS 10'b0000000000
`endif

module tb_design_top;
  import uvm_pkg::*;
  import tile_pkg::*;
  import cluster_pkg::*;
  import cluster_map_pkg::*;
  import design_uvm_pkg::*;
  import `TESTS_PKG_NAME::*;

  localparam int LANES = DEFAULT_LANES;

  logic clk;
  initial clk = 1'b0;
  always #5 clk = ~clk;

  cluster_if   c (.clk(clk));
  ref_lanes_if r (.clk(clk));

  initial begin
    c.rst_n = 1'b0;
    repeat (4) @(negedge clk);
    c.rst_n = 1'b1;
  end

  // The tiles and the cluster under test, running the split design in 64 lanes
  system_cluster #(.TILES(TILES), .LANES(LANES), .BUGS(`SYSTEM_BUGS)) dut (
    .clk, .rst_n(c.rst_n),
    .load_we(c.load_we), .load_sel(c.load_sel), .load_tile(c.load_tile), .load_addr(c.load_addr),
    .load_wdata(c.load_wdata),
    .row_we(c.row_we), .row_re(c.row_re), .row_tile(c.row_tile), .row_addr(c.row_addr),
    .row_wdata(c.row_wdata), .row_rdata(c.row_rdata), .row_rvalid(c.row_rvalid),
    .start(c.start), .busy(c.busy), .done(c.done), .error(c.error), .cycles(c.cycles)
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
    cfg.ref_vif = r;
    cfg.min_dist = DEFAULT_MIN_DIST;      // system_cluster builds every tile with the tile's default
    if ($value$plusargs("PROG=%s", prog)) cfg.prog_file = prog;
    uvm_config_db #(lanes_cfg)::set(null, "*", "cfg", cfg);
    uvm_config_db #(virtual cluster_if)::set(null, "*", "cluster_vif", c);
    run_test();
  end
endmodule
