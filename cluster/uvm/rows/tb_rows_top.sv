// tb_rows_top: the cluster under the row-level UVM environment.
//
//   make sim TEST=rows_stall_test         make regress
//
// The cluster's ports are a cluster_if, driven and watched by one agent. CLUSTER_TILES sets the
// number of tiles (default 3), CLUSTER_BUGS the planted bugs (`make mutants`): the tests must
// then fail.
`ifndef CLUSTER_BUGS
  `define CLUSTER_BUGS 4'b0000
`endif

module tb_rows_top;
  import uvm_pkg::*;
  import tile_pkg::*;
  import cluster_pkg::*;
  import rows_uvm_pkg::*;
  import rows_tests_pkg::*;

  logic clk;
  initial clk = 1'b0;
  always #5 clk = ~clk;

  cluster_if c (.clk(clk));

  initial begin
    c.rst_n = 1'b0;
    repeat (4) @(negedge clk);
    c.rst_n = 1'b1;
  end

  cluster #(.TILES(TILES), .XCHG_DEPTH(XCHG_DEPTH), .BUGS(`CLUSTER_BUGS)) dut (
    .clk, .rst_n(c.rst_n),
    .load_we(c.load_we), .load_sel(c.load_sel), .load_tile(c.load_tile), .load_addr(c.load_addr),
    .load_wdata(c.load_wdata),
    .row_we(c.row_we), .row_re(c.row_re), .row_tile(c.row_tile), .row_addr(c.row_addr),
    .row_wdata(c.row_wdata), .row_rdata(c.row_rdata), .row_rvalid(c.row_rvalid),
    .start(c.start), .busy(c.busy), .done(c.done), .error(c.error), .cycles(c.cycles)
  );

  initial begin
    cluster_agent_cfg   cfg = new("cfg");
    isa_skip_name_check no_check = new();
    uvm_coreservice_t::get().set_component_visitor(no_check);
    cfg.vif = c;
    uvm_config_db #(cluster_agent_cfg)::set(null, "uvm_test_top.env.agent.*", "cfg", cfg);
    run_test();
  end
endmodule
