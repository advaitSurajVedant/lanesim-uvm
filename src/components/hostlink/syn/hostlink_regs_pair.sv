// hostlink_regs_pair: hostlink_regs in front of hostlink, with a register on every bus port, for
// synthesis and place and route only (make synth, make depth, make fmax). Not part of the design:
// the top level wires the CPU's bus to hostlink_regs itself.
//
// A CPU's bus outputs and inputs are registers. The registers here stand in for them, so the
// paths from the bus through hostlink_regs into the FIFOs, and back to the bus, start and end at
// a register and are timed. Without them a place and route out of context would not time those
// paths at all.
module hostlink_regs_pair
  import hostlink_pkg::*;
(
  input  logic                host_clk,
  input  logic                cluster_clk,
  input  logic                rst_n,

  // bus side, registered here as a CPU would
  input  logic                bus_valid_d,
  input  logic [31:0]         bus_addr_d,
  input  logic [31:0]         bus_wdata_d,
  input  logic [3:0]          bus_wstrb_d,
  output logic                bus_ready_q,
  output logic [31:0]         bus_rdata_q,

  // cluster side, as hostlink
  output logic                load_we,
  output logic [1:0]          load_sel,
  output logic [TILE_W-1:0]   load_tile,
  output logic [LADDR_W-1:0]  load_addr,
  output logic [DATA_W-1:0]   load_wdata,
  output logic                row_we,
  output logic                row_re,
  output logic [TILE_W-1:0]   row_tile,
  output logic [ROWF_W-1:0]   row_addr,
  output logic [ROW_W-1:0]    row_wdata,
  input  logic [ROW_W-1:0]    row_rdata,
  input  logic                row_rvalid,
  output logic                start,
  input  logic                busy,
  input  logic                done,
  input  logic                error,
  input  logic [31:0]         cycles
);

  // the CPU's registers
  logic             bus_valid, bus_ready;
  logic [31:0]      bus_addr, bus_wdata, bus_rdata;
  logic [3:0]       bus_wstrb;

  // between hostlink_regs and hostlink
  logic             cmd_valid, cmd_ready, rsp_valid, rsp_ready;
  cmd_t             cmd;
  logic [RSP_W-1:0] rsp;

  // the bus registers have no reset: this module only measures paths
  always_ff @(posedge host_clk) begin
    bus_valid   <= bus_valid_d;
    bus_addr    <= bus_addr_d;
    bus_wdata   <= bus_wdata_d;
    bus_wstrb   <= bus_wstrb_d;
    bus_ready_q <= bus_ready;
    bus_rdata_q <= bus_rdata;
  end

  hostlink_regs u_regs (
    .host_clk, .rst_n,
    .bus_valid, .bus_ready, .bus_addr, .bus_wdata, .bus_wstrb, .bus_rdata,
    .cmd_valid, .cmd_ready, .cmd, .rsp_valid, .rsp_ready, .rsp
  );

  hostlink u_link (
    .host_clk, .cluster_clk, .rst_n,
    .cmd_valid, .cmd_ready, .cmd, .rsp_valid, .rsp_ready, .rsp,
    .load_we, .load_sel, .load_tile, .load_addr, .load_wdata,
    .row_we, .row_re, .row_tile, .row_addr, .row_wdata, .row_rdata, .row_rvalid,
    .start, .busy, .done, .error, .cycles
  );

endmodule
