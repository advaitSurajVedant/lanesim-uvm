// cpu_regs: the status register, the value register and fault.
//
//   status   bit 0 done, bit 1 pass, bit 2 fail. Written by a store to 0x4000_0000 that
//            enables byte 0; the other bits read 0.
//   value    32 bits, written byte by byte by a store to 0x4000_0004.
//   fault    set by the core's trap or by an unmapped access; sticky until reset.
//
// All three are control registers with an asynchronous reset to 0, and drive the pins directly.
module cpu_regs
  import cpu_pkg::*;
#(
  parameter logic [N_BUGS-1:0] BUGS = '0
) (
  input  logic        clk,
  input  logic        rst_n,

  // from cpu_map and the core
  input  logic        map_status_we,
  input  logic [3:0]  map_value_we,
  input  logic        map_unmapped,
  input  logic [31:0] core_wdata,
  input  logic        core_trap,

  // read back by cpu_map
  output logic [31:0] regs_status,
  output logic [31:0] regs_value,

  // pins
  output logic        done,
  output logic        pass,
  output logic        fail,
  output logic        fault
);
  logic [2:0] status;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      status     <= '0;
      regs_value <= '0;
      fault      <= 1'b0;
    end else begin
      if (map_status_we) status <= core_wdata[2:0];
      for (int b = 0; b < 4; b++)
        if (map_value_we[b] || (BUGS[BUG_STATUS_VAL] && map_status_we))
          regs_value[8*b +: 8] <= core_wdata[8*b +: 8];
      if (map_unmapped || (core_trap && !BUGS[BUG_TRAP])) fault <= 1'b1;
    end
  end

  assign regs_status = {29'b0, status};
  assign done        = status[STATUS_DONE];
  assign pass        = status[STATUS_PASS];
  assign fail        = status[STATUS_FAIL];
endmodule
