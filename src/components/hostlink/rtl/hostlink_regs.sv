// hostlink_regs: the register front-end of the hostlink, for a CPU. A bus slave on one side, the
// hostlink's host side on the other, all on host_clk. src/components/hostlink/README.md (Register front-end) is
// the specification.
//
//   offset  name    read                                  write
//   0x00    CMD0    data 31:0 as held                     data 31:0
//   0x04    CMD1    data 63:32 as held                    data 63:32
//   0x08    CMD2    data 95:64 as held                    data 95:64
//   0x0C    CMD3    the fields last pushed, in place      push: op 31:30, tile 29:20, addr 19:0;
//                                                         waits for cmd_ready
//   0x10    STATUS  {30'b0, cmd_ready, rsp_valid}         ignored
//   0x14    RSP0    rsp[31:0]; waits for rsp_valid        ignored
//   0x18    RSP1    rsp[63:32]; waits, then takes         ignored
//   0x1C    SIZES   the parameter SIZES                   ignored
//
// Only bus_addr[4:2] is decoded. bus_wstrb 0000 is a read, 1111 a write, anything else is
// ignored and answered at once.
//
// The push sends the command {op, tile, addr, data} (hostlink_pkg): op from CMD3[31:30], the low
// TILE_W bits of CMD3[29:20], for a LOAD addr = {CMD3[19:18], the low LADDR_W bits of CMD3[17:0]},
// for any other op the low ROWF_W bits of CMD3[15:0], and the low DATA_W bits of {CMD2, CMD1,
// CMD0}. Only the bits a command takes are held; the others read 0.
//
// No transfer is held in a register. bus_ready, bus_rdata, cmd_valid, cmd and rsp_ready come from
// the bus and from cmd_ready, rsp_valid and rsp in the same clock. A CMD3 write pushes on the edge
// that ends it, an RSP1 read takes on the edge that ends it, so each happens exactly once however
// long the transfer waits, and a reset finds nothing half done.
//
// Registers: data (CMD0 to CMD2) and the op, tile and addr of the last push (CMD3), all reset to
// 0; live, low in reset and in the first clock after.
//
// BUG plants the bugs BUG_REGS_* of hostlink_pkg. 0 = none.
module hostlink_regs
  import hostlink_pkg::*;
#(
  parameter logic [REG_W-1:0]  SIZES = '0,  // returned by a read of SIZES; the top level sets it
  parameter logic [N_BUGS-1:0] BUG   = '0   // planted bugs, one bit each (hostlink_pkg); 0 = none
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

  localparam int OP_W = $bits(cmd_op_e);

  // Build-time checks: every width of the machine must fit its field of the registers.
  if (TILE_W > C3_TILE_W || LADDR_W > C3_LADDR_W || ROWF_W > C3_ROWF_W || DATA_W > C_DATA_W)
  begin : g_bad_widths
    $fatal(1, {"hostlink_regs: TILE_W = %0d, LADDR_W = %0d, ROWF_W = %0d, DATA_W = %0d; ",
               "the registers hold at most %0d, %0d, %0d, %0d"},
           TILE_W, LADDR_W, ROWF_W, DATA_W, C3_TILE_W, C3_LADDR_W, C3_ROWF_W, C_DATA_W);
  end

  logic [DATA_W-1:0]    data;           // CMD0, CMD1, CMD2: the bits a command takes
  cmd_op_e              held_op;        // CMD3: the op, tile and addr of the last push
  logic [TILE_W-1:0]    held_tile;
  logic [ADDR_W-1:0]    held_addr;
  logic                 live;           // out of reset for one clock or more
  logic                 late_ack;       // BUG_REGS_LATE_ACK only: a push one clock ago

  regs_e                sel;
  logic                 asked, rd, wr;
  logic                 push_ask;       // a CMD3 write is asked for
  logic                 rsp_ask;        // an RSP0 or RSP1 read is asked for
  logic [DATA_REGS-1:0] wr_data;        // a store to CMD0, CMD1, CMD2
  cmd_op_e              push_op;
  logic                 load_form;      // the push's addr is taken in the LOAD form
  logic [REG_W-1:0]     cmd3_rd;        // CMD3 as read
  logic [C_DATA_W-1:0]  data_rd;        // {CMD2, CMD1, CMD0} as read

  // Bits the decode does not use.
  logic                 unused;
  assign unused = ^{bus_addr[31:5], bus_addr[1:0]};

  // ---- Decode ---------------------------------------------------------------------------------

  assign sel        = regs_e'(bus_addr[4:2]);
  assign asked      = bus_valid && live;
  assign rd         = bus_wstrb == 4'b0000;
  assign wr         = bus_wstrb == 4'b1111;
  assign push_ask   = asked && wr && sel == R_CMD3;
  assign rsp_ask    = asked && rd && (sel == R_RSP0 || sel == R_RSP1);
  assign wr_data[0] = asked && wr && (sel == R_CMD0 || (BUG[BUG_REGS_CMD1_LOW] && sel == R_CMD1));
  assign wr_data[1] = asked && wr && sel == R_CMD1 && !BUG[BUG_REGS_CMD1_LOW];
  assign wr_data[2] = asked && wr && sel == R_CMD2;

  // ---- To the hostlink: the command, CMD3's addr by op ----------------------------------------

  assign push_op   = cmd_op_e'(bus_wdata[C3_OP +: OP_W]);
  assign load_form = push_op == CMD_LOAD || BUG[BUG_REGS_LOAD_ADDR];

  assign cmd_valid = push_ask;
  always_comb begin
    cmd.op   = push_op;
    cmd.tile = bus_wdata[C3_TILE +: TILE_W];
    cmd.addr = load_form ? {bus_wdata[C3_KIND +: KIND_W], bus_wdata[LADDR_W-1:0]}
                         : ADDR_W'(bus_wdata[ROWF_W-1:0]);
    cmd.data = data;
  end
  assign rsp_ready = asked && rd && (sel == R_RSP1 || (BUG[BUG_REGS_RSP0_TAKE] && sel == R_RSP0));

  // ---- To the bus -----------------------------------------------------------------------------

  always_comb begin
    if (!asked)        bus_ready = 1'b0;
    else if (push_ask) bus_ready = BUG[BUG_REGS_NO_WAIT]  ? 1'b1 :
                                   BUG[BUG_REGS_LATE_ACK] ? late_ack : cmd_ready;
    else if (rsp_ask)  bus_ready = rsp_valid;
    else               bus_ready = 1'b1;
  end

  // CMD3 as read: the held fields at their places, the addr by the held op.
  always_comb begin
    cmd3_rd = '0;
    cmd3_rd[C3_OP +: OP_W]     = held_op;
    cmd3_rd[C3_TILE +: TILE_W] = held_tile;
    if (held_op == CMD_LOAD) begin
      cmd3_rd[C3_KIND +: KIND_W] = held_addr[LADDR_W +: KIND_W];
      cmd3_rd[LADDR_W-1:0]       = held_addr[LADDR_W-1:0];
    end else begin
      cmd3_rd[ROWF_W-1:0]        = held_addr[ROWF_W-1:0];
    end
  end

  assign data_rd = C_DATA_W'(data);

  // Every value of sel is a register, so the case has no default.
  always_comb begin
    bus_rdata = '0;
    if (rd) begin
      case (sel)
        R_CMD0:   bus_rdata = data_rd[0 * REG_W +: REG_W];
        R_CMD1:   bus_rdata = data_rd[1 * REG_W +: REG_W];
        R_CMD2:   bus_rdata = data_rd[2 * REG_W +: REG_W];
        R_CMD3:   bus_rdata = cmd3_rd;
        R_STATUS: bus_rdata = REG_W'({cmd_ready, rsp_valid});
        R_RSP0:   bus_rdata = rsp[REG_W-1:0];
        R_RSP1:   bus_rdata = rsp[RSP_W-1:REG_W];
        R_SIZES:  bus_rdata = SIZES;
      endcase
    end
  end

  // ---- Registers ------------------------------------------------------------------------------

  always_ff @(posedge host_clk or negedge rst_n) begin
    if (!rst_n) begin
      live      <= 1'b0;
      late_ack  <= 1'b0;
      data      <= '0;
      held_op   <= CMD_WRITE;
      held_tile <= '0;
      held_addr <= '0;
    end else begin
      live     <= 1'b1;
      late_ack <= BUG[BUG_REGS_LATE_ACK] && push_ask && cmd_ready && !late_ack;
      for (int i = 0; i < DATA_W; i++)
        if (wr_data[i / REG_W]) data[i] <= bus_wdata[i % REG_W];
      if (push_ask && bus_ready) begin
        held_op   <= cmd.op;
        held_tile <= cmd.tile;
        held_addr <= cmd.addr;
      end
    end
  end

endmodule
