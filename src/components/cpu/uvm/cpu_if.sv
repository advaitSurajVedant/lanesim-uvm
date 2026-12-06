// cpu_if: the cpu's ports and the probes on the core's memory interface, as the UVM responder,
// monitors and sequences see them. src/components/cpu/README.md defines the ports and the memory map.
//
// The bus responder drives bus_ready and bus_rdata on the falling edge of clk; the monitors
// sample on the rising edge. The sequences change rst_n on a falling edge.
interface cpu_if;
  // clock and reset, made by tb_cpu_top and the sequences
  logic        clk;
  logic        rst_n;

  // external bus
  logic        bus_valid;
  logic        bus_ready;
  logic [31:0] bus_addr;
  logic [31:0] bus_wdata;
  logic [3:0]  bus_wstrb;
  logic [31:0] bus_rdata;

  // input stream
  logic        in_valid;
  logic        in_ready;
  logic [31:0] in_data;

  // status pins
  logic        done;
  logic        pass;
  logic        fail;
  logic [31:0] value;
  logic        fault;

  // Testbench-only probes (not ports), assigned by tb_cpu_top from inside the cpu: the core's
  // memory interface as the core sees it, its trap output, and the address of the instruction
  // it executes (coverage only, to name the cause of a trap).
  logic        core_valid;
  logic        core_instr;
  logic        core_ready;
  logic [31:0] core_addr;
  logic [31:0] core_wdata;
  logic [3:0]  core_wstrb;
  logic [31:0] core_rdata;
  logic        core_trap;
  logic [31:0] core_pc;
endinterface
