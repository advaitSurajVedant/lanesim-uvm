// lanesim_sdp_ram: a simple dual-port block RAM, written the way FPGA tools infer one.
//
// One write port and one read port, both on clk. The read is synchronous: the address is taken
// on a clock edge and the data appears after it. With OUT_REG = 1 the data passes through the
// RAM's own output register as well (the "DO_REG" option of AMD 7-series block RAM), which adds a
// clock of latency and takes the slow clock-to-out of the RAM array off the next stage's path.
//
// Read-during-write to the same address on the same edge returns the OLD data ("read first").
// The v1 tile relies on exactly that, and its bypass covers the gap.
//
//   latency, OUT_REG = 0:  raddr on edge n  -> rdata valid after edge n
//   latency, OUT_REG = 1:  raddr on edge n  -> rdata valid after edge n + 1
module lanesim_sdp_ram #(
  parameter int WIDTH   = 64,
  parameter int DEPTH   = 1024,
  parameter bit OUT_REG = 1'b1
) (
  input  logic                     clk,
  input  logic                     we,
  input  logic [$clog2(DEPTH)-1:0] waddr,
  input  logic [WIDTH-1:0]         wdata,
  input  logic                     re,
  input  logic [$clog2(DEPTH)-1:0] raddr,
  output logic [WIDTH-1:0]         rdata
);
  (* ram_style = "block" *) logic [WIDTH-1:0] mem [DEPTH];
  logic [WIDTH-1:0] latch;

  always_ff @(posedge clk) begin
    if (we) mem[waddr] <= wdata;
  end

  always_ff @(posedge clk) begin
    if (re) latch <= mem[raddr];      // nonblocking: a same-edge write is not seen (read first)
  end

  if (OUT_REG) begin : g_oreg
    always_ff @(posedge clk) rdata <= latch;
  end else begin : g_noreg
    assign rdata = latch;
  end
endmodule
