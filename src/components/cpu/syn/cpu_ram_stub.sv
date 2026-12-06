// A stand-in for cpu_ram, for counting logic levels only (tools/depth.py, `make depth-lanesim` in
// the main directory). Not a RAM, and never simulated.
//
// As src/components/tile/syn/tile_sdp_ram_stub.sv: the inputs go into registers (so a path into
// the RAM ends there) and the read data comes out of a register named sram_array_q, which
// depth.py treats as the RAM's access time. cpu_ram has no output register beyond the block
// RAM's own read, so rdata is sram_array_q.
module cpu_ram #(
  parameter int    WORDS = 4096,
  parameter string INIT  = ""
) (
  input  logic                     clk,
  input  logic [3:0]               wstrb,
  input  logic [$clog2(WORDS)-1:0] waddr,
  input  logic [31:0]              wdata,
  input  logic                     re,
  input  logic [$clog2(WORDS)-1:0] raddr,
  output logic [31:0]              rdata
);
  localparam int A = $clog2(WORDS);
  (* keep *) logic [3:0]  in_we;
  (* keep *) logic        in_re;
  (* keep *) logic [A-1:0] in_waddr, in_raddr;
  (* keep *) logic [31:0] in_wdata;
  (* keep *) logic [31:0] sram_array_q;
  always_ff @(posedge clk) begin
    in_we <= wstrb; in_re <= re; in_waddr <= waddr; in_raddr <= raddr; in_wdata <= wdata;
  end
  // any function of the captured inputs will do; this one is one gate deep
  always_ff @(posedge clk)
    for (int i = 0; i < 32; i++)
      sram_array_q[i] <= in_wdata[i] ^ in_raddr[i % A] ^ in_waddr[i % A] ^ in_we[i % 4] ^ in_re;
  assign rdata = sram_array_q;
  wire unused = ^INIT.len();
endmodule
