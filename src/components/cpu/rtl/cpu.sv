// cpu: the soft CPU that runs the controller's program. The PicoRV32 core (vendor/picorv32,
// unmodified, not this repository's work) with a RAM, the address decode, the status pins and
// the input stream.
//
// src/components/cpu/README.md is the specification: the ports, the memory map and the core's configuration.
// This file only connects the blocks; each module's header says what it does.
//
//   block    module     does
//   -------  ---------  ------------------------------------------------------------------
//   u_core   picorv32   the RV32I core, native memory interface and look-ahead read
//   u_map    cpu_map    address decode: RAM, status registers, input stream, external bus, unmapped
//   u_ram    cpu_ram    RAM_WORDS words, byte enables, synchronous read
//   u_regs   cpu_regs   status, value, fault
module cpu
  import cpu_pkg::*;
#(
  parameter int                RAM_WORDS = 4096,   // RAM size in 32-bit words, a power of two
  parameter string             RAM_INIT  = "",     // $readmemh file for the RAM, "" for none
  parameter logic [N_BUGS-1:0] BUGS      = '0,     // planted bugs, one bit each (cpu_pkg); 0 = none
  // core timing options (src/components/cpu/README.md, Decisions); only the measurements change them
  parameter bit                TWO_STAGE_SHIFT   = 1'b1,
  parameter bit                BARREL_SHIFTER    = 1'b1,
  parameter bit                TWO_CYCLE_COMPARE = 1'b0,
  parameter bit                TWO_CYCLE_ALU     = 1'b0,
  parameter bit                REGS_DUALPORT     = 1'b1
) (
  input  logic        clk,
  input  logic        rst_n,          // active low, released in step with clk

  // input stream: a word is taken on a clock where in_valid and in_ready are both high
  input  logic        in_valid,
  output logic        in_ready,
  input  logic [31:0] in_data,

  // external bus: 0x8000_0000 and above
  output logic        bus_valid,
  input  logic        bus_ready,
  output logic [31:0] bus_addr,
  output logic [31:0] bus_wdata,
  output logic [3:0]  bus_wstrb,
  input  logic [31:0] bus_rdata,

  // status pins, set by the program
  output logic        done,
  output logic        pass,
  output logic        fail,
  output logic [31:0] value,
  output logic        fault           // sticky until reset: a trap or an unmapped access
);
  localparam int AW = $clog2(RAM_WORDS);

  // picorv32
  logic        core_trap;
  logic        core_valid;
  logic [31:0] core_addr;
  logic [31:0] core_wdata;
  logic [3:0]  core_wstrb;
  logic        core_la_read;
  logic [31:0] core_la_addr;
  // cpu_map
  logic        map_ready;
  logic [31:0] map_rdata;
  logic        map_ram_re;
  logic [AW-1:0] map_ram_raddr;
  logic [3:0]  map_ram_wstrb;
  logic [AW-1:0] map_ram_waddr;
  logic        map_status_we;
  logic [3:0]  map_value_we;
  logic        map_unmapped;
  // cpu_ram
  logic [31:0] ram_rdata;
  // cpu_regs
  logic [31:0] regs_status;
  logic [31:0] regs_value;

  // core outputs this component does not use
  // verilator lint_off UNUSEDSIGNAL
  logic        core_instr;          // the testbench's monitor reads it
  logic        core_la_write;
  logic [31:0] core_la_wdata;
  logic [3:0]  core_la_wstrb;
  logic        core_pcpi_valid;
  logic [31:0] core_pcpi_insn, core_pcpi_rs1, core_pcpi_rs2;
  logic [31:0] core_eoi;
  logic        core_trace_valid;
  logic [35:0] core_trace_data;
  // verilator lint_on UNUSEDSIGNAL

  picorv32 #(
    .ENABLE_COUNTERS      (1'b0),
    .ENABLE_COUNTERS64    (1'b0),
    .ENABLE_REGS_16_31    (1'b1),
    .ENABLE_REGS_DUALPORT (REGS_DUALPORT),
    .LATCHED_MEM_RDATA    (1'b0),
    .TWO_STAGE_SHIFT      (TWO_STAGE_SHIFT),
    .BARREL_SHIFTER       (BARREL_SHIFTER),
    .TWO_CYCLE_COMPARE    (TWO_CYCLE_COMPARE),
    .TWO_CYCLE_ALU        (TWO_CYCLE_ALU),
    .COMPRESSED_ISA       (1'b0),
    .CATCH_MISALIGN       (1'b1),
    .CATCH_ILLINSN        (1'b1),
    .ENABLE_PCPI          (1'b0),
    .ENABLE_MUL           (1'b0),
    .ENABLE_FAST_MUL      (1'b0),
    .ENABLE_DIV           (1'b0),
    .ENABLE_IRQ           (1'b0),
    .ENABLE_TRACE         (1'b0),
    .REGS_INIT_ZERO       (1'b0),
    .PROGADDR_RESET       (32'h0000_0000),
    .STACKADDR            (32'(4 * RAM_WORDS))
  ) u_core (
    .clk          (clk),
    .resetn       (rst_n),
    .trap         (core_trap),
    .mem_valid    (core_valid),
    .mem_instr    (core_instr),
    .mem_ready    (map_ready),
    .mem_addr     (core_addr),
    .mem_wdata    (core_wdata),
    .mem_wstrb    (core_wstrb),
    .mem_rdata    (map_rdata),
    .mem_la_read  (core_la_read),
    .mem_la_write (core_la_write),
    .mem_la_addr  (core_la_addr),
    .mem_la_wdata (core_la_wdata),
    .mem_la_wstrb (core_la_wstrb),
    .pcpi_valid   (core_pcpi_valid),
    .pcpi_insn    (core_pcpi_insn),
    .pcpi_rs1     (core_pcpi_rs1),
    .pcpi_rs2     (core_pcpi_rs2),
    .pcpi_wr      (1'b0),
    .pcpi_rd      (32'b0),
    .pcpi_wait    (1'b0),
    .pcpi_ready   (1'b0),
    .irq          (32'b0),
    .eoi          (core_eoi),
    .trace_valid  (core_trace_valid),
    .trace_data   (core_trace_data)
  );

  cpu_map #(.RAM_WORDS(RAM_WORDS), .BUGS(BUGS)) u_map (
    .clk, .rst_n,
    .core_valid, .map_ready, .core_addr, .core_wdata, .core_wstrb, .map_rdata,
    .core_la_read, .core_la_addr,
    .map_ram_re, .map_ram_raddr, .map_ram_wstrb, .map_ram_waddr, .ram_rdata,
    .map_status_we, .map_value_we, .map_unmapped, .regs_status, .regs_value,
    .in_valid, .in_ready, .in_data,
    .bus_valid, .bus_ready, .bus_addr, .bus_wdata, .bus_wstrb, .bus_rdata
  );

  cpu_ram #(.WORDS(RAM_WORDS), .INIT(RAM_INIT)) u_ram (
    .clk,
    .wstrb (map_ram_wstrb),
    .waddr (map_ram_waddr),
    .wdata (core_wdata),
    .re    (map_ram_re),
    .raddr (map_ram_raddr),
    .rdata (ram_rdata)
  );

  cpu_regs #(.BUGS(BUGS)) u_regs (
    .clk, .rst_n,
    .map_status_we, .map_value_we, .map_unmapped, .core_wdata, .core_trap,
    .regs_status, .regs_value,
    .done, .pass, .fail, .fault
  );

  assign value = regs_value;
endmodule
