// tile_decode: stages DEC1 and DEC2. Turns each row field into a physical row (the bank rule,
// tile_pkg::phys_row) and checks that every source is in its memory bank.
//
//   DEC1   bank rule, part 1: compare each row with ff_base, in two halves of the address;
//          memory bank check (source k must have addr[2:1] == k)
//   DEC2   bank rule, part 2: combine the halves, flip addr[0] of flip-flop rows.
//          dec2_psrc drives the state memory's read addresses.
//
// The bank rule is split over two stages because the AW-bit compare with ff_base would
// otherwise be the longest path in the tile. ff_base does not change during a run, so part 1 is
// a table lookup. The address is split into a low half of CMP_LO_W bits and a high half of
// CMP_HI_W bits (tile_pkg; 5 and 5 at AW = 10). For each value v of the high half the tables hold
// v > and v == the high half of ff_base, for each value v of the low half v >= the low half of
// ff_base (a 2**half-to-1 mux instead of a comparator). The tables are loaded from cfg_ff_base on
// every clock while the tile is idle. The host's row port (tile_state) splits the bank rule the
// same way and looks up the same tables.
module tile_decode
  import tile_pkg::*;
(
  input  logic          clk,
  input  logic          rst_n,

  input  logic          busy,
  input  logic          bank,
  input  logic [AW-1:0] cfg_ff_base,

  // from IF2
  input  logic          if2_valid,
  input  logic          if2_last,
  input  instr_t        if2_ir,
  input  logic          if2_lut,
  input  logic          if2_edge,
  input  logic          if2_known,

  // DEC1
  output logic          dec1_valid,
  output logic          dec1_unknown,     // an unknown opcode: runs as a NOP

  // DEC2, to RD1 and to the state memory
  output logic          dec2_valid,
  output logic          dec2_wr,          // a LUT: it writes a row
  output logic          dec2_edge,
  output logic          dec2_stop,        // the last word of program memory, and not EDGE
  output logic          dec2_bad_bank,    // a LUT with a source outside its memory bank
  output logic [15:0]   dec2_tt,
  output phys_t         dec2_psrc [4],
  output phys_t         dec2_pdst,

  // the compare tables, to the host's row port in tile_state
  output logic [(1 << CMP_HI_W)-1:0] dec_gt_hi_tab,
  output logic [(1 << CMP_HI_W)-1:0] dec_eq_hi_tab,
  output logic [(1 << CMP_LO_W)-1:0] dec_ge_lo_tab
);

  typedef struct packed { logic gt_hi, eq_hi, ge_lo; } ffcmp_t;

  function automatic ffcmp_t ff_compare(row_t r);
    ffcmp_t c;
    c.gt_hi = dec_gt_hi_tab[r.addr[AW-1:CMP_LO_W]];
    c.eq_hi = dec_eq_hi_tab[r.addr[AW-1:CMP_LO_W]];
    c.ge_lo = dec_ge_lo_tab[r.addr[CMP_LO_W-1:0]];
    return c;
  endfunction

  function automatic phys_t ff_flip(row_t r, ffcmp_t c, logic cur_bank);
    logic in_ff;
    in_ff = c.gt_hi | (c.eq_hi & c.ge_lo);
    return {r.addr[AW-1:1], r.addr[0] ^ (in_ff & (cur_bank ^ r.nb))};
  endfunction

  logic        dec1_wr, dec1_edge, dec1_stop;
  logic [15:0] dec1_tt;
  row_t        dec1_src [4];
  row_t        dec1_dst;
  ffcmp_t      dec1_scmp [4];
  ffcmp_t      dec1_dcmp;
  logic        dec1_bad_bank;

  row_t        dec2_src [4];
  row_t        dec2_dst;
  ffcmp_t      dec2_scmp [4];
  ffcmp_t      dec2_dcmp;

  always_comb begin
    dec1_bad_bank = 1'b0;
    for (int k = 0; k < 4; k++) begin
      dec1_scmp[k] = ff_compare(dec1_src[k]);
      if (dec1_src[k].addr[2:1] != 2'(k)) dec1_bad_bank = 1'b1;
      dec2_psrc[k] = ff_flip(dec2_src[k], dec2_scmp[k], bank);
    end
    dec1_dcmp = ff_compare(dec1_dst);
    dec2_pdst = ff_flip(dec2_dst, dec2_dcmp, bank);
  end

  always_ff @(posedge clk) begin
    // One loop over the high half's values; CMP_HI_W >= CMP_LO_W, so v mod 2**CMP_LO_W reaches
    // every entry of the low table (twice when the halves differ, with the same value).
    if (!busy)
      for (int v = 0; v < (1 << CMP_HI_W); v++) begin
        dec_gt_hi_tab[v] <= CMP_HI_W'(v) >  cfg_ff_base[AW-1:CMP_LO_W];
        dec_eq_hi_tab[v] <= CMP_HI_W'(v) == cfg_ff_base[AW-1:CMP_LO_W];
        dec_ge_lo_tab[v % (1 << CMP_LO_W)] <= CMP_LO_W'(v) >= cfg_ff_base[CMP_LO_W-1:0];
      end
  end

  // Datapath registers (no reset: they only matter when the matching valid bit is set)
  always_ff @(posedge clk) begin
    dec1_tt   <= if2_ir.tt;
    dec1_src  <= '{if2_ir.src0, if2_ir.src1, if2_ir.src2, if2_ir.src3};
    dec1_dst  <= if2_ir.dst;

    dec2_tt   <= dec1_tt;
    dec2_src  <= dec1_src;
    dec2_dst  <= dec1_dst;
    dec2_scmp <= dec1_scmp;
    dec2_dcmp <= dec1_dcmp;
  end

  // valid: a real slot; wr: a LUT that writes; edge/stop: the end of the run
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      {dec1_valid, dec1_wr, dec1_edge, dec1_stop, dec1_unknown}  <= '0;
      {dec2_valid, dec2_wr, dec2_edge, dec2_stop, dec2_bad_bank} <= '0;
    end else begin
      dec1_valid   <= if2_valid;
      dec1_wr      <= if2_valid && if2_lut;
      dec1_edge    <= if2_valid && if2_edge;
      dec1_stop    <= if2_valid && if2_last && !if2_edge;
      dec1_unknown <= if2_valid && !if2_known;

      {dec2_valid, dec2_wr, dec2_edge, dec2_stop} <= {dec1_valid, dec1_wr, dec1_edge, dec1_stop};
      dec2_bad_bank <= dec1_valid && dec1_wr && dec1_bad_bank;
    end
  end

endmodule
