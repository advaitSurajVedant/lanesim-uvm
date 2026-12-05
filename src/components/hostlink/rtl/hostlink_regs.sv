// hostlink_regs: the register front-end of the hostlink, for a CPU. A bus slave on one side, the
// hostlink's host side on the other, all on host_clk. src/components/hostlink/README.md (Register front-end) is
// the specification.
//
//   offset  name    read                               write
//   0x00    CMD0    command bits 31:0                  command bits 31:0
//   0x04    CMD1    command bits 63:32                 command bits 63:32
//   0x08    CMD2    the 29 bits last pushed            push {bus_wdata[28:0], CMD1, CMD0}; waits for cmd_ready
//   0x0C    STATUS  {30'b0, cmd_ready, rsp_valid}      ignored
//   0x10    RSP0    rsp[31:0]; waits for rsp_valid     ignored
//   0x14    RSP1    rsp[63:32]; waits, then takes      ignored
//   other   0                                          ignored
//
// Only bus_addr[4:2] is decoded. bus_wstrb 0000 is a read, 1111 a write, anything else is
// ignored and answered at once.
//
// No transfer is held in a register. bus_ready, bus_rdata, cmd_valid, cmd and rsp_ready come from
// the bus and from cmd_ready, rsp_valid and rsp in the same clock. A CMD2 write pushes on the edge
// that ends it, an RSP1 read takes on the edge that ends it, so each happens exactly once however
// long the transfer waits, and a reset finds nothing half done.
//
// Registers: cmd0, cmd1, cmd2 (reset to 0) and live, low in reset and in the first clock after.
//
// BUG plants the bugs BUG_REGS_* of hostlink_pkg. 0 = none.
module hostlink_regs
  import hostlink_pkg::*;
#(
  parameter logic [N_BUGS-1:0] BUG = '0      // planted bugs, one bit each (hostlink_pkg); 0 = none
) (
  input  logic             host_clk,
  input  logic             rst_n,           // asynchronous, released in step with host_clk

  // bus side: the CPU's master port
  input  logic             bus_valid,
  output logic             bus_ready,
  input  logic [31:0]      bus_addr,
  input  logic [31:0]      bus_wdata,
  input  logic [3:0]       bus_wstrb,
  output logic [31:0]      bus_rdata,

  // host side of the hostlink
  output logic             cmd_valid,
  input  logic             cmd_ready,
  output cmd_t             cmd,
  input  logic             rsp_valid,
  output logic             rsp_ready,
  input  logic [RSP_W-1:0] rsp
);

  localparam int CMD2_W = CMD_W - 64;   // 29: op, tile, addr, data[74:64]

  typedef enum logic [2:0] {
    R_CMD0   = 3'd0,
    R_CMD1   = 3'd1,
    R_CMD2   = 3'd2,
    R_STATUS = 3'd3,
    R_RSP0   = 3'd4,
    R_RSP1   = 3'd5
  } reg_e;

  logic [31:0]       cmd0, cmd1;
  logic [CMD2_W-1:0] cmd2;
  logic              live;              // out of reset for one clock or more
  logic              late_ack;          // BUG_REGS_LATE_ACK only: a push one clock ago

  reg_e              sel;
  logic              asked, rd, wr;
  logic              push_ask;          // a CMD2 write is asked for
  logic              rsp_ask;           // an RSP0 or RSP1 read is asked for
  logic              wr_cmd0, wr_cmd1;

  // Bits the decode does not use.
  logic              unused;
  assign unused = ^{bus_addr[31:5], bus_addr[1:0], bus_wdata[31:CMD2_W]};

  // ---- Decode ---------------------------------------------------------------------------------

  assign sel      = reg_e'(bus_addr[4:2]);
  assign asked    = bus_valid && live;
  assign rd       = bus_wstrb == 4'b0000;
  assign wr       = bus_wstrb == 4'b1111;
  assign push_ask = asked && wr && sel == R_CMD2;
  assign rsp_ask  = asked && rd && (sel == R_RSP0 || sel == R_RSP1);
  assign wr_cmd0  = asked && wr && (sel == R_CMD0 || (BUG[BUG_REGS_CMD1_LOW] && sel == R_CMD1));
  assign wr_cmd1  = asked && wr && sel == R_CMD1 && !BUG[BUG_REGS_CMD1_LOW];

  // ---- To the hostlink ------------------------------------------------------------------------

  assign cmd_valid = push_ask;
  assign cmd       = cmd_t'({bus_wdata[CMD2_W-1:0], cmd1, cmd0});
  assign rsp_ready = asked && rd && (sel == R_RSP1 || (BUG[BUG_REGS_RSP0_TAKE] && sel == R_RSP0));

  // ---- To the bus -----------------------------------------------------------------------------

  always_comb begin
    if (!asked)        bus_ready = 1'b0;
    else if (push_ask) bus_ready = BUG[BUG_REGS_NO_WAIT]  ? 1'b1 :
                                   BUG[BUG_REGS_LATE_ACK] ? late_ack : cmd_ready;
    else if (rsp_ask)  bus_ready = rsp_valid;
    else               bus_ready = 1'b1;
  end

  always_comb begin
    bus_rdata = '0;
    if (rd) begin
      case (sel)
        R_CMD0:   bus_rdata = cmd0;
        R_CMD1:   bus_rdata = cmd1;
        R_CMD2:   bus_rdata = 32'(cmd2);
        R_STATUS: bus_rdata = {30'b0, cmd_ready, rsp_valid};
        R_RSP0:   bus_rdata = rsp[31:0];
        R_RSP1:   bus_rdata = rsp[63:32];
        default:  bus_rdata = '0;
      endcase
    end
  end

  // ---- Registers ------------------------------------------------------------------------------

  always_ff @(posedge host_clk or negedge rst_n) begin
    if (!rst_n) begin
      live     <= 1'b0;
      late_ack <= 1'b0;
      cmd0     <= '0;
      cmd1     <= '0;
      cmd2     <= '0;
    end else begin
      live     <= 1'b1;
      late_ack <= BUG[BUG_REGS_LATE_ACK] && push_ask && cmd_ready && !late_ack;
      if (wr_cmd0) cmd0 <= bus_wdata;
      if (wr_cmd1) cmd1 <= bus_wdata;
      if (push_ask && bus_ready) cmd2 <= bus_wdata[CMD2_W-1:0];
    end
  end

endmodule
