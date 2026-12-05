// tb_isa_top: the tile under the instruction-level UVM environment.
//
//   make isa-sim ISA_TEST=isa_bypass_test         make isa-regress
//
// The tile's host port is a tile_if, driven and watched by one agent. Build with
// +define+TILE_FWD=5'b11110 (any 5-bit mask) to switch forwarding paths off, or with
// +define+TILE_BUGS=1'b1 to plant a bug in the row port (`make mutants`): the tests must then fail.
`ifndef TILE_FWD
  `define TILE_FWD 5'b11111
`endif
`ifndef TILE_BUGS
  `define TILE_BUGS 1'b0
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

  tile #(.FWD(`TILE_FWD), .BUGS(`TILE_BUGS)) dut (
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
