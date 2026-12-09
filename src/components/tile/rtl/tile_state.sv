// tile_state: the state memory. 2**AW rows of LANES bits, as 4 RAMs ("memory banks") of
// 2**(AW - 2) rows (1,024 and 256 at AW = 10), and the host's row port in front of them.
//
// Each memory bank has one read port and one write port. During a run, bank k's read port
// serves source k of the instruction in DEC2 (so the 4 sources of a LUT are read in the same
// clock, one per bank), and the write port of the bank that holds WB's destination row takes
// the result. Between runs the host reads and writes one row at a time through the same ports.
//
// The row port has two register stages in front of the memory banks:
//
//   P   the port: row_we and row_re (taken only while busy is low), row_addr, row_wdata
//   T   the row translated by the bank rule, with the valid bits and the write data. Like the
//       pipeline (DEC1, DEC2), the bank rule is split: T holds the row's compare with ff_base,
//       looked up in tile_decode's tables, and the flip of addr[0] by `bank` is done on the way
//       to the memory bank's address. The memory bank is addr[2:1], which the flip never changes
//
// While T holds a host access the memory banks serve it; otherwise they serve the pipeline. An
// access taken in the last clock before busy rises reaches T two clocks later, before the first
// instruction reaches DEC2 (5 clocks after start), so the two never meet (tile_sva checks it).
// The compare sees cfg_ff_base as it was in the clock of the access (the tables are loaded from
// it at that clock edge). The flip sees `bank` two clocks later; `bank` only changes at the end
// of a run, and an access is taken only while busy is low, so that is the same `bank`.
//
// Timing: an address taken on clock edge n gives data after edge n + 1 (the RAM's output
// register). For the pipeline that is: addressed from DEC2, array access in RD1, data in RD2.
// For the host: row_rdata is valid with row_rvalid, ROW_RD_LAT clocks after row_re (tile_pkg).
// A write lands 2 clocks after row_we.
//
// Datapath registers of the row port (row fields, offsets, data) have no reset: they only
// matter under a valid bit that has one.
module tile_state
  import tile_pkg::*;
#(
  parameter int                     LANES = DEFAULT_LANES,
  parameter logic [TILE_N_BUGS-1:0] BUGS  = '0         // planted bugs, one bit each (tile_pkg)
) (
  input  logic             clk,
  input  logic             rst_n,

  input  logic             busy,
  input  logic             bank,
  // tile_decode's compare tables (loaded from cfg_ff_base while idle): for every value v of the
  // high half v > and v == the high half of ff_base, for every v of the low half v >= its low half
  input  logic [(1 << CMP_HI_W)-1:0] dec_gt_hi_tab,
  input  logic [(1 << CMP_HI_W)-1:0] dec_eq_hi_tab,
  input  logic [(1 << CMP_LO_W)-1:0] dec_ge_lo_tab,

  // host port
  input  logic             row_we,
  input  logic             row_re,
  input  row_t             row_addr,
  input  logic [LANES-1:0] row_wdata,
  output logic [LANES-1:0] row_rdata,
  output logic             row_rvalid,
  output logic             row_t_host,     // stage T holds a host access (checked by tile_sva)

  // pipeline read: source k from memory bank k
  input  phys_t            dec2_psrc [4],
  output logic [LANES-1:0] bk_rdata [N_BANKS],

  // pipeline write: the result in WB
  input  logic             wb_valid,
  input  logic             wb_wr,
  input  phys_t            wb_dst,
  input  logic [LANES-1:0] wb_y
);

  // Clocks from an address in stage T to its row at the memory bank's output (array, output
  // register): ROW_RD_LAT less the two port stages P and T.
  localparam int BK_LAT = ROW_RD_LAT - 2;
  // The planted bug TILE_BUG_RD_EARLY takes the row one clock before it is there.
  localparam int RD_TAP = BUGS[TILE_BUG_RD_EARLY] ? BK_LAT - 2 : BK_LAT - 1;


  // ---- P: the port ---------------------------------------------------------------------------
  logic             p_we, p_re;
  row_t             p_addr;
  logic [LANES-1:0] p_wdata;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      p_we <= 1'b0;
      p_re <= 1'b0;
    end else begin
      p_we <= row_we && !busy;
      p_re <= row_re && !busy;
    end
  end

  always_ff @(posedge clk) begin
    p_addr  <= row_addr;
    p_wdata <= row_wdata;
  end

  // ---- T: the translated row -----------------------------------------------------------------
  logic               t_we, t_re;
  row_t               t_addr;
  logic               t_gt_hi, t_eq_hi, t_ge_lo;   // the row's compare with ff_base
  logic [LANES-1:0]   t_wdata;
  logic [1:0]         t_bk;
  phys_t              t_row;
  logic [BANK_AW-1:0] t_off;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      t_we       <= 1'b0;
      t_re       <= 1'b0;
      row_t_host <= 1'b0;
    end else begin
      t_we       <= p_we;
      t_re       <= p_re;
      row_t_host <= p_we || p_re;
    end
  end

  always_ff @(posedge clk) begin
    t_addr  <= p_addr;
    t_gt_hi <= dec_gt_hi_tab[p_addr.addr[AW-1:CMP_LO_W]];
    t_eq_hi <= dec_eq_hi_tab[p_addr.addr[AW-1:CMP_LO_W]];
    t_ge_lo <= dec_ge_lo_tab[p_addr.addr[CMP_LO_W-1:0]];
    t_wdata <= p_wdata;
  end

  // The bank rule (tile_pkg::phys_row) from the compare: flip addr[0] of a flip-flop row.
  assign t_row = {t_addr.addr[AW-1:1],
                  t_addr.addr[0] ^ ((t_gt_hi | (t_eq_hi & t_ge_lo)) & (bank ^ t_addr.nb))};
  assign t_bk  = bank_of(t_row);
  assign t_off = offset_of(t_row);

  // ---- The memory banks: the host's access in T, else the pipeline ---------------------------
  for (genvar b = 0; b < N_BANKS; b++) begin : g_bank
    logic               we;
    logic [BANK_AW-1:0] waddr, raddr;
    logic [LANES-1:0]   wdata;

    always_comb begin
      if (row_t_host) begin
        we    = t_we && t_bk == 2'(b);
        waddr = t_off;
        wdata = t_wdata;
        raddr = t_off;
      end else begin
        we    = wb_valid && wb_wr && bank_of(wb_dst) == 2'(b);
        waddr = offset_of(wb_dst);
        wdata = wb_y;
        raddr = offset_of(dec2_psrc[b]);
      end
      // The planted bug TILE_BUG_ROW_TOP drops the top bit of the address in the memory bank,
      // the top bit of the physical row, for every access.
      if (BUGS[TILE_BUG_ROW_TOP]) begin
        waddr[BANK_AW-1] = 1'b0;
        raddr[BANK_AW-1] = 1'b0;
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

  // ---- The row read: BK_LAT clocks after T, from the memory bank it went to -------------------
  logic [BK_LAT-1:0] rd_q;                       // rd_q[i]: a host read left T i + 1 clocks ago
  logic [1:0]        rd_bk_q [BK_LAT];           // and the memory bank it went to

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) rd_q <= '0;
    else        rd_q <= BK_LAT'({rd_q, t_re});
  end

  always_ff @(posedge clk) begin
    rd_bk_q[0] <= t_bk;
    for (int i = 1; i < BK_LAT; i++) rd_bk_q[i] <= rd_bk_q[i - 1];
  end

  assign row_rdata  = bk_rdata[rd_bk_q[RD_TAP]];
  assign row_rvalid = rd_q[RD_TAP];

endmodule
