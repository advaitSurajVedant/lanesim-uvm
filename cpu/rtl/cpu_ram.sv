// cpu_ram: the cpu's RAM, WORDS words of 32 bits with byte enables, written the way FPGA tools
// infer a block RAM. Program and data.
//
// One write port and one read port, both on clk. The read is synchronous: the address is taken
// on a clock edge and the word appears after it, then stays until the next read. The cpu never
// reads and writes in the same clock, so read-during-write does not matter.
//
// INIT names a file for $readmemh, one 32-bit word per line from address 0. "" leaves the RAM
// as the FPGA or the simulator starts it. A reset does not change the RAM.
module cpu_ram #(
  parameter int    WORDS = 4096,
  parameter string INIT  = ""
) (
  input  logic                     clk,

  // write port: wstrb[k] writes byte k (bits 8k+7:8k)
  input  logic [3:0]               wstrb,
  input  logic [$clog2(WORDS)-1:0] waddr,
  input  logic [31:0]              wdata,

  // read port
  input  logic                     re,
  input  logic [$clog2(WORDS)-1:0] raddr,
  output logic [31:0]              rdata
);
  (* ram_style = "block" *) logic [31:0] mem [WORDS];

  initial begin
    if (INIT != "") $readmemh(INIT, mem);
  end

  always_ff @(posedge clk) begin
    for (int b = 0; b < 4; b++)
      if (wstrb[b]) mem[waddr][8*b +: 8] <= wdata[8*b +: 8];
  end

  // datapath register: no reset; it only matters in the clock after re
  always_ff @(posedge clk) begin
    if (re) rdata <= mem[raddr];
  end
endmodule
