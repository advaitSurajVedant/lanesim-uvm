// tile_state: the state memory. 1,024 rows of LANES bits, as 4 RAMs ("memory banks") of 256 rows.
//
// Each memory bank has one read port and one write port. During a run, bank k's read port
// serves source k of the instruction in DEC2 (so the 4 sources of a LUT are read in the same
// clock, one per bank), and the write port of the bank that holds WB's destination row takes
// the result. While the tile is idle the host reads and writes one row at a time through the
// same ports.
//
// Timing: an address taken on clock edge n gives data after edge n + 1 (the RAM's output
// register). For the pipeline that is: addressed from DEC2, array access in RD1, data in RD2.
// For the host: row_rdata is valid with row_rvalid, 2 clocks after row_re.
module tile_state
  import tile_pkg::*;
#(
  parameter int LANES = DEFAULT_LANES
) (
  input  logic             clk,
  input  logic             rst_n,

  input  logic             busy,
  input  logic             bank,
  input  logic [AW-1:0]    cfg_ff_base,

  // host port
  input  logic             row_we,
  input  logic             row_re,
  input  row_t             row_addr,
  input  logic [LANES-1:0] row_wdata,
  output logic [LANES-1:0] row_rdata,
  output logic             row_rvalid,

  // pipeline read: source k from memory bank k
  input  phys_t            dec2_psrc [4],
  output logic [LANES-1:0] bk_rdata [N_BANKS],

  // pipeline write: the result in WB
  input  logic             wb_valid,
  input  logic             wb_wr,
  input  phys_t            wb_dst,
  input  logic [LANES-1:0] wb_y
);

  phys_t      host_row;
  logic [1:0] host_bk_q [2];                     // the bank a host read went to, 1 and 2 clocks ago
  logic [1:0] re_pipe;

  assign host_row = phys_row(row_addr, cfg_ff_base, bank);

  for (genvar b = 0; b < N_BANKS; b++) begin : g_bank
    logic               we;
    logic [BANK_AW-1:0] waddr, raddr;
    logic [LANES-1:0]   wdata;

    always_comb begin
      if (busy) begin
        we    = wb_valid && wb_wr && bank_of(wb_dst) == 2'(b);
        waddr = offset_of(wb_dst);
        wdata = wb_y;
        raddr = offset_of(dec2_psrc[b]);
      end else begin
        we    = row_we && bank_of(host_row) == 2'(b);
        waddr = offset_of(host_row);
        wdata = row_wdata;
        raddr = offset_of(host_row);
      end
    end

    tile_sdp_ram #(.WIDTH(LANES), .DEPTH(1 << BANK_AW), .OUT_REG(1'b1)) u_bank (
      .clk  (clk),
      .we   (we),
      .waddr(waddr),
      .wdata(wdata),
      .re   (1'b1),
      .raddr(raddr),
      .rdata(bk_rdata[b])
    );
  end

  assign row_rdata  = bk_rdata[host_bk_q[1]];
  assign row_rvalid = re_pipe[1];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      host_bk_q <= '{2'd0, 2'd0};
      re_pipe   <= '0;
    end else begin
      host_bk_q <= '{bank_of(host_row), host_bk_q[0]};
      re_pipe   <= {re_pipe[0], row_re && !busy};
    end
  end

endmodule
