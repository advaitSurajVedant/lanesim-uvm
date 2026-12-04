// tb_isa_top: v0 and the pipelined tile side by side under the instruction-level UVM environment.
//
//   make isa-sim TEST=isa_bypass_test         make isa-regress         make isa-regress-v2
//
// Both tiles are reset together and each has its own host port (lanesim_if) and agent. The tile
// under test is v1, or v2 with +define+ISA_V2. Build with +define+V1_BYPASS=0 (v1) or
// +define+V2_FWD=0 (v2) to switch the forwarding off (`make mutants`, `make mutants-v2`): the tests must then fail.
`ifndef V1_BYPASS
  `define V1_BYPASS 3'b111
`endif
`ifndef V2_FWD
  `define V2_FWD 5'b11111
`endif

module tb_isa_top;
  import uvm_pkg::*;
  import lanesim_pkg::*;
  import isa_uvm_pkg::*;
  import isa_tests_pkg::*;

  logic clk;
  initial clk = 1'b0;
  always #5 clk = ~clk;

  lanesim_if t0 (.clk(clk));     // v0, the reference
  lanesim_if t2 (.clk(clk));     // v1 or v2, under test

  initial begin
    t0.rst_n = 1'b0;
    t2.rst_n = 1'b0;
    repeat (4) @(negedge clk);
    t0.rst_n = 1'b1;
    t2.rst_n = 1'b1;
  end

  lanesim_tile_v0_sync u_v0 (
    .clk, .rst_n(t0.rst_n), .cfg_ff_base(t0.ff_base),
    .prog_we(t0.prog_we), .prog_addr(t0.prog_addr), .prog_wdata(t0.prog_wdata),
    .row_we(t0.row_we), .row_re(t0.row_re), .row_addr(t0.row_addr), .row_wdata(t0.row_wdata),
    .row_rdata(t0.row_rdata), .row_rvalid(t0.row_rvalid),
    .start(t0.start), .busy(t0.busy), .done(t0.done), .error(t0.error), .cycles(t0.cycles)
  );

`ifdef ISA_V2
  localparam string DUT = "v2";
  localparam int unsigned BANKS = 4;
  lanesim_tile_v2 #(.FWD(`V2_FWD)) u_v2 (
`else
  localparam string DUT = "v1";
  localparam int unsigned BANKS = 1;
  lanesim_tile_v1 #(.BYPASS(`V1_BYPASS)) u_v1 (
`endif
    .clk, .rst_n(t2.rst_n), .cfg_ff_base(t2.ff_base),
    .prog_we(t2.prog_we), .prog_addr(t2.prog_addr), .prog_wdata(t2.prog_wdata),
    .row_we(t2.row_we), .row_re(t2.row_re), .row_addr(t2.row_addr), .row_wdata(t2.row_wdata),
    .row_rdata(t2.row_rdata), .row_rvalid(t2.row_rvalid),
    .start(t2.start), .busy(t2.busy), .done(t2.done), .error(t2.error), .cycles(t2.cycles)
  );

  initial begin
    tile_agent_cfg  c0 = new("c0");
    tile_agent_cfg  c2 = new("c2");
    isa_skip_name_check no_check = new();
    uvm_coreservice_t::get().set_component_visitor(no_check);
    c0.vif = t0; c0.tile = "v0";
    isa_gen_pkg::g_dut   = DUT;
    isa_gen_pkg::g_banks = BANKS;
    c2.vif = t2; c2.tile = DUT;
    uvm_config_db #(tile_agent_cfg)::set(null, "uvm_test_top.env.ag_v0.*", "cfg", c0);
    uvm_config_db #(tile_agent_cfg)::set(null, "uvm_test_top.env.ag_v1.*", "cfg", c2);
    run_test();
  end
endmodule
