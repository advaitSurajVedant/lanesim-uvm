// tb_cpu_top: the cpu under its UVM environment.
//
//   make sim TEST=cpu_ext_test SEED=3         make regress
//
// One clock of 10 ns. rst_n starts low; the sequences release it once a program is in the RAM.
// The RAM starts with no file (RAM_INIT = ""): a sequence loads each program through the
// hierarchy while rst_n is low. -GRAM_INIT='"<hex file>"' builds the cpu with that file in its
// RAM from time 0, the way the top level builds it (cpu_init_test, make coverage).
//
// Build with +define+CPU_BUGS=9'b000000010 (any mask of cpu_pkg's BUG_* bits) to plant bugs
// (`make mutants`): the tests must then fail. The core's timing options can be changed for a
// measurement with -G on this module's parameters (`make perf CORE_OPTS=...`).
`ifndef CPU_BUGS
  `define CPU_BUGS 9'b000000000
`endif

module tb_cpu_top #(
  parameter bit TWO_STAGE_SHIFT   = 1'b1,
  parameter bit BARREL_SHIFTER    = 1'b1,
  parameter bit TWO_CYCLE_COMPARE = 1'b0,
  parameter bit TWO_CYCLE_ALU     = 1'b0,
  parameter bit REGS_DUALPORT     = 1'b1,
  parameter string RAM_INIT       = ""
);
  import uvm_pkg::*;
  import cpu_pkg::*;
  import cpu_uvm_pkg::*;
  import cpu_tests_pkg::*;

  cpu_if cif ();

  initial begin
    cif.clk   = 1'b0;
    cif.rst_n = 1'b0;
    forever #5 cif.clk = ~cif.clk;
  end

  cpu #(
    .RAM_WORDS(RAM_WORDS), .RAM_INIT(RAM_INIT), .BUGS(`CPU_BUGS),
    .TWO_STAGE_SHIFT(TWO_STAGE_SHIFT), .BARREL_SHIFTER(BARREL_SHIFTER),
    .TWO_CYCLE_COMPARE(TWO_CYCLE_COMPARE), .TWO_CYCLE_ALU(TWO_CYCLE_ALU),
    .REGS_DUALPORT(REGS_DUALPORT)
  ) dut (
    .clk(cif.clk), .rst_n(cif.rst_n),
    .in_valid(cif.in_valid), .in_ready(cif.in_ready), .in_data(cif.in_data),
    .bus_valid(cif.bus_valid), .bus_ready(cif.bus_ready), .bus_addr(cif.bus_addr),
    .bus_wdata(cif.bus_wdata), .bus_wstrb(cif.bus_wstrb), .bus_rdata(cif.bus_rdata),
    .done(cif.done), .pass(cif.pass), .fail(cif.fail), .value(cif.value), .fault(cif.fault)
  );

  // probes: the core's memory interface, its trap, the address of its instruction
  assign cif.core_valid = dut.core_valid;
  assign cif.core_instr = dut.core_instr;
  assign cif.core_ready = dut.map_ready;
  assign cif.core_addr  = dut.core_addr;
  assign cif.core_wdata = dut.core_wdata;
  assign cif.core_wstrb = dut.core_wstrb;
  assign cif.core_rdata = dut.map_rdata;
  assign cif.core_trap  = dut.core_trap;
  assign cif.core_pc    = dut.u_core.reg_pc;

  // program loading, in reset: a sequence asks through cpu_ram_load (cpu_uvm_pkg)
  always @(negedge cif.clk) begin
    if (cpu_ram_load::req) begin
      $readmemh(cpu_ram_load::file, dut.u_ram.mem);
      cpu_ram_load::req = 1'b0;
    end
  end

  initial begin
    cpu_cfg             cfg      = new("cfg");
    cpu_skip_name_check no_check = new();
    uvm_coreservice_t::get().set_component_visitor(no_check);
    cfg.vif = cif;
    uvm_config_db #(cpu_cfg)::set(null, "*", "cfg", cfg);
    run_test();
  end
endmodule
