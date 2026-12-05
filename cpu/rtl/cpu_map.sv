// cpu_map: the address decode between the core's memory interface and the RAM, the status
// registers and the external bus (the memory map in cpu_pkg).
//
//   RAM        read: the core's look-ahead read (core_la_read, core_la_addr) starts the RAM's
//              read one clock before core_valid, so the word is there in the clock of the
//              request. write: in the clock of the request. Answers at once.
//   status     cpu_regs holds them; write strobes go there. Answers at once.
//   external   bus_valid = core_valid for an external address; the core holds the address, data
//              and byte enables until bus_ready, which is the core's ready. No register between.
//   unmapped   answers at once with 0 and pulses map_unmapped.
//
// Everything is combinational from the core's registered outputs (one register exists only
// for a planted bug). While rst_n is low nothing is
// written and bus_valid is low, also between the fall of rst_n and the next clock edge.
module cpu_map
  import cpu_pkg::*;
#(
  parameter int                RAM_WORDS = 4096,
  parameter logic [N_BUGS-1:0] BUGS      = '0
) (
  input  logic                         clk,
  input  logic                         rst_n,

  // the core's memory interface (picorv32 native interface and its look-ahead read)
  input  logic                         core_valid,
  output logic                         map_ready,
  input  logic [31:0]                  core_addr,
  input  logic [31:0]                  core_wdata,
  input  logic [3:0]                   core_wstrb,
  output logic [31:0]                  map_rdata,
  input  logic                         core_la_read,
  // verilator lint_off UNUSEDSIGNAL
  input  logic [31:0]                  core_la_addr,      // only the RAM's word address is used
  // verilator lint_on UNUSEDSIGNAL

  // RAM
  output logic                         map_ram_re,
  output logic [$clog2(RAM_WORDS)-1:0] map_ram_raddr,
  output logic [3:0]                   map_ram_wstrb,
  output logic [$clog2(RAM_WORDS)-1:0] map_ram_waddr,
  input  logic [31:0]                  ram_rdata,

  // status registers (cpu_regs)
  output logic                         map_status_we,     // write byte 0 of the status register
  output logic [3:0]                   map_value_we,      // write these bytes of value
  output logic                         map_unmapped,      // an unmapped access, this clock
  input  logic [31:0]                  regs_status,
  input  logic [31:0]                  regs_value,

  // external bus
  output logic                         bus_valid,
  input  logic                         bus_ready,
  output logic [31:0]                  bus_addr,
  output logic [31:0]                  bus_wdata,
  output logic [3:0]                   bus_wstrb,
  input  logic [31:0]                  bus_rdata
);
  localparam int AW = $clog2(RAM_WORDS);

  region_e region;
  logic    req;           // a request, outside reset
  logic    waited;        // the request was there and not answered in the clock before
                          // (BUG_VALID_DROP only; no logic is left of it without the bug)

  always_comb begin
    region = region_of(core_addr, RAM_WORDS);
    if (BUGS[BUG_RAM_ALIAS] && core_addr[31:30] == 2'b00) region = REGION_RAM;
  end

  assign req = rst_n && core_valid;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) waited <= 1'b0;
    else        waited <= core_valid && !map_ready;
  end

  // RAM
  assign map_ram_re    = rst_n && core_la_read;
  assign map_ram_raddr = core_la_addr[AW+1:2];
  assign map_ram_waddr = core_addr[AW+1:2];
  always_comb begin
    map_ram_wstrb = (req && region == REGION_RAM) ? core_wstrb : 4'b0000;
    if (BUGS[BUG_BYTE_ORDER])
      map_ram_wstrb = {map_ram_wstrb[0], map_ram_wstrb[1], map_ram_wstrb[2], map_ram_wstrb[3]};
  end

  // status registers
  assign map_status_we = req && region == REGION_STATUS && core_wstrb[0];
  assign map_value_we  = (req && region == REGION_VALUE) ? core_wstrb : 4'b0000;
  assign map_unmapped  = req && region == REGION_NONE && !BUGS[BUG_NO_FAULT];

  // external bus: the core's outputs are registers and stay put until ready
  assign bus_valid = req && region == REGION_EXT && !(BUGS[BUG_VALID_DROP] && waited);
  assign bus_addr  = core_addr;
  assign bus_wdata = core_wdata;
  assign bus_wstrb = core_wstrb;

  // answer and read data
  always_comb begin
    map_ready = region == REGION_EXT ? bus_ready : 1'b1;
    case (region)
      REGION_RAM:    map_rdata = ram_rdata;
      REGION_STATUS: map_rdata = regs_status;
      REGION_VALUE:  map_rdata = regs_value;
      REGION_EXT:    map_rdata = BUGS[BUG_EXT_RDATA] ? ram_rdata : bus_rdata;
      default:       map_rdata = '0;
    endcase
  end
endmodule
