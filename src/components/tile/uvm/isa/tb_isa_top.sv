// tb_isa_top: the tile under the instruction-level UVM environment.
//
//   make isa-sim ISA_TEST=isa_bypass_test         make isa-regress
//
// The tile's host port is a tile_if, driven and watched by one agent. Build with
// +define+TILE_MIN_DIST=n (1 to 6) for a tile with that MIN_DIST: the model, the programs and the
// coverage follow it (isa_gen_pkg::MIN_DIST). Build with +define+TILE_BUGS=4'b.... to plant bugs
// (tile_pkg, `make mutants`): the tests must then fail.
`ifndef TILE_BUGS
  `define TILE_BUGS '0
`endif

module tb_isa_top;
  import uvm_pkg::*;
  import tile_pkg::*;
  import isa_uvm_pkg::*;
  import isa_tests_pkg::*;

  logic clk;
  initial clk = 1'b0;
  always #5 clk = ~clk;

  tile_if t (.clk(clk));

  initial begin
    t.rst_n = 1'b0;
    repeat (4) @(negedge clk);
    t.rst_n = 1'b1;
  end

  tile #(.MIN_DIST(isa_gen_pkg::MIN_DIST), .BUGS(`TILE_BUGS)) dut (
    .clk, .rst_n(t.rst_n), .cfg_ff_base(t.ff_base),
    .prog_we(t.prog_we), .prog_addr(t.prog_addr), .prog_wdata(t.prog_wdata),
    .row_we(t.row_we), .row_re(t.row_re), .row_addr(t.row_addr), .row_wdata(t.row_wdata),
    .row_rdata(t.row_rdata), .row_rvalid(t.row_rvalid),
    .start(t.start), .busy(t.busy), .done(t.done), .error(t.error), .cycles(t.cycles)
  );

  initial begin
    tile_agent_cfg      cfg = new("cfg");
    isa_skip_name_check no_check = new();
    uvm_coreservice_t::get().set_component_visitor(no_check);
    cfg.vif = t;
    uvm_config_db #(tile_agent_cfg)::set(null, "uvm_test_top.env.agent.*", "cfg", cfg);
    run_test();
  end
endmodule
