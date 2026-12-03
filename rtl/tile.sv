// lanesim_tile_v2: the LaneSim tile as a 10-stage pipeline with banked state memory.
//
// v1 keeps 4 full copies of the state memory so that the 4 sources of a LUT can be read in the
// same clock. v2 keeps ONE copy, split into 4 banks of 256 rows, and source k of a LUT must come
// from bank k. Each bank has one read port and one write port, so the 4 reads of an instruction
// still happen in the same clock, one per bank, and the tile still issues one instruction per
// clock. State memory: 4 x 256 x 64 bits, a quarter of v1's 4 x 1,024 x 64.
//
// Why not one RAM read 4 times instead (one source per stage, RD0..RD3)? Because the pipeline
// holds 4 instructions in those 4 stages at once: in every clock one of them reads its src0,
// another its src1, and so on, so the RAM must still answer 4 reads per clock. Staggering the
// reads moves them in time; it does not reduce how many happen per clock. Banking does: each read
// goes to a different RAM. docs/reviews/003-v2-banked-pipeline/README.md has the details.
//
// Banks. A row's physical address (after the bank rule) is split as
//     bank   = phys[2:1]
//     offset = {phys[9:3], phys[0]}           (8 bits, 256 rows per bank)
// so the two rows of a flip-flop pair (2k, 2k+1, differing only in bit 0) are in the same bank,
// and the bank rule (which only flips bit 0) never moves a row to another bank. The instruction
// set does not change; a program is legal on v2 if every LUT's source k has addr[2:1] == k, and
// the compiler arranges that (lsc --banks 4). Rows 0-7 are 4 pairs of constants, 0 and 1, one
// pair per bank, so an unused source can always read a constant from its own bank. A LUT that
// breaks the rule sets `error` (its result is then undefined). The destination may be any bank.
//
// The pipeline. One clock per stage, one instruction per clock, every RAM access in a stage of
// its own followed by a stage that only registers its output (as an ASIC SRAM macro wants):
//
//   stage  holds                        does
//   -----  ---------------------------  -----------------------------------------------------------
//   PC     pc                           program SRAM address
//   IF1    (program SRAM array)         program SRAM access
//   IF2    (program SRAM output reg)    decode the opcode; EDGE or the last slot stops fetch
//   DEC1   dec1_*                       bank rule, part 1: compare each row with ff_base, in two
//                                       5-bit halves; bank-legality check
//   DEC2   dec2_*                       bank rule, part 2: combine the halves, flip addr[0] of
//                                       flip-flop rows; drive the 4 bank SRAMs' read addresses
//   RD1    rd1_*  (bank SRAM arrays)    bank SRAM access; forwarding hits for RD2 compared here
//   RD2    rd2_*  (bank SRAM out regs)  forward results 3, 4, 5 slots old (wb, wb1, wb2)
//   OP     op_*                         forward the result 2 slots old (wb)
//   EX     ex_*                         forward the result 1 slot old (wb), 64 16-to-1 muxes
//   WB     wb_*                         write y into bank dst[2:1]
//
// Forwarding. A LUT writes its row at the end of WB, 9 clocks after issue; one issued d slots
// later latches its read address at the end of DEC2, d + 4 clocks after the writer issued. So the
// RAM has the result only for d >= 6. For d = 1..5 the result is picked up on the way: the
// reader's operand passes RD2, OP and EX, and in each of those stages the writer is in WB or
// just behind it. Each stage overrides what the stage before chose, and later stages see younger
// writers, so the youngest write wins without a priority encoder. Every row compare is done one
// stage early and registered, so a forwarding mux has a registered select:
//
//   d   reader in   writer in    compared in (writer then in)
//   1   EX          wb           OP  (EX)
//   2   OP          wb           RD2 (EX)
//   3   RD2         wb           RD1 (EX)
//   4   RD2         wb1          RD1 (WB)
//   5   RD2         wb2          RD1 (wb1)
//
// The only path from one instruction's result to the next one's is wb_y -> 2:1 mux -> 16:1 mux
// -> wb_y, which is the shortest loop a pipeline with this instruction set can have: the stages
// in front of EX cost nothing per instruction, only 4 clocks more at the end of a run.
// Every other path between registers was then measured (scripts/depth.py) and split where it was
// longer than that loop plus a little: the ff_base compare of the bank rule is spread over DEC1
// and DEC2, the end of program memory and the cycle counter's next value are worked out ahead of
// time, and error is set from registered flags. scripts/depth.py has the numbers.
//
// FWD has one bit per forwarding path (bit 0: d = 1, ..., bit 4: d = 5) so the testbench can
// remove each path on its own and check that it notices.
//
// EDGE. As in v1, EDGE flows down to WB; then the bank flips, done pulses and the tile goes idle.
// N instructions keep the tile busy N + 9 clocks (start to done: N + 10).
//
// Host port: the same as v1 (row reads answer 2 clocks after row_re, flagged by row_rvalid).
module lanesim_tile_v2
  import lanesim_pkg::*;
#(
  parameter int LANES      = DEFAULT_LANES,
  parameter int PROG_DEPTH = 1024,
  parameter logic [4:0] FWD = 5'b11111,
  parameter int TT_COPIES  = 4
) (
  input  logic                          clk,
  input  logic                          rst_n,

  input  logic [AW-1:0]                 cfg_ff_base,   // first flip-flop row (even, >= 8);
                                                       // set it at least one clock before start

  input  logic                          prog_we,
  input  logic [$clog2(PROG_DEPTH)-1:0] prog_addr,
  input  instr_t                        prog_wdata,

  input  logic                          row_we,
  input  logic                          row_re,
  input  row_t                          row_addr,
  input  logic [LANES-1:0]              row_wdata,
  output logic [LANES-1:0]              row_rdata,
  output logic                          row_rvalid,

  input  logic                          start,
  output logic                          busy,
  output logic                          done,
  output logic                          error,
  output logic [31:0]                   cycles
);

  localparam int PAW   = $clog2(PROG_DEPTH);
  localparam int GROUP = LANES / TT_COPIES;
  localparam int NB    = 4;                      // banks
  localparam int BAW   = AW - 2;                 // address bits inside a bank

  typedef logic [AW-1:0]    phys_t;
  typedef logic [LANES-1:0] lanes_t;

  function automatic logic [1:0] bank_of(phys_t p);
    return p[2:1];
  endfunction
  function automatic logic [BAW-1:0] offset_of(phys_t p);
    return {p[AW-1:3], p[0]};
  endfunction

  // The bank rule (lanesim_pkg::phys_row) in two halves, one per stage. Part 1 compares a row's
  // address with ff_base, the upper and lower 5 bits separately; part 2 combines the halves into
  // "this is a flip-flop row" and flips addr[0] if the bank says so. ff_base does not change
  // during a run, so part 1 is a table lookup: for each value v of a 5-bit half, the tables hold
  // v > ff_base[9:5], v == ff_base[9:5] and v >= ff_base[4:0] (a 32-to-1 mux instead of a
  // comparator). The tables are loaded from cfg_ff_base on every clock while the tile is idle.
  typedef struct packed { logic gt_hi, eq_hi, ge_lo; } ffcmp_t;

  logic [31:0] gt_hi_tab, eq_hi_tab, ge_lo_tab;

  function automatic ffcmp_t ff_compare(row_t r);
    ffcmp_t c;
    c.gt_hi = gt_hi_tab[r.addr[AW-1:5]];
    c.eq_hi = eq_hi_tab[r.addr[AW-1:5]];
    c.ge_lo = ge_lo_tab[r.addr[4:0]];
    return c;
  endfunction

  function automatic phys_t ff_flip(row_t r, ffcmp_t c, logic bank);
    logic in_ff;
    in_ff = c.gt_hi | (c.eq_hi & c.ge_lo);
    return {r.addr[AW-1:1], r.addr[0] ^ (in_ff & (bank ^ r.nb))};
  endfunction

  logic bank;                                    // which row of each flip-flop pair is current

  // ============================================================================================
  // PC, IF1, IF2: fetch one instruction per clock until EDGE (or the end of program memory)
  // ============================================================================================
  logic           fetching;
  logic [PAW-1:0] pc;
  logic           pc_last;                       // pc is the last word of program memory
  logic           if1_valid, if1_last, if2_valid, if2_last;
  instr_t         if2_ir;                        // program SRAM output register
  logic           if2_lut, if2_edge, if2_known, kill;

  lanesim_sdp_ram #(.WIDTH(IW), .DEPTH(PROG_DEPTH), .OUT_REG(1'b1)) u_prog (
    .clk  (clk),
    .we   (prog_we && !busy),
    .waddr(prog_addr),
    .wdata(prog_wdata),
    .re   (fetching),
    .raddr(pc),
    .rdata(if2_ir)
  );

  assign if2_lut   = (if2_ir.op == OP_LUT);
  assign if2_edge  = (if2_ir.op == OP_EDGE);
  assign if2_known = if2_lut || if2_edge || (if2_ir.op == OP_NOP);
  // EDGE (or the last word of program memory) in IF2: stop fetching, squash IF1 and PC behind it
  assign kill      = if2_valid && (if2_edge || if2_last);

  // ============================================================================================
  // Pipeline registers. valid: a real slot; wr: a LUT that writes; edge/stop: end of the run.
  // ============================================================================================
  logic        dec1_valid, dec1_wr, dec1_edge, dec1_stop, dec1_unknown;
  logic [15:0] dec1_tt;
  row_t        dec1_src [4];
  row_t        dec1_dst;

  logic        dec2_valid, dec2_wr, dec2_edge, dec2_stop, dec2_bad_bank;
  logic [15:0] dec2_tt;
  row_t        dec2_src [4];
  row_t        dec2_dst;
  ffcmp_t      dec2_scmp [4];
  ffcmp_t      dec2_dcmp;

  logic        rd1_valid, rd1_wr, rd1_edge, rd1_stop;
  logic [15:0] rd1_tt;
  phys_t       rd1_src [4];
  phys_t       rd1_dst;

  logic        rd2_valid, rd2_wr, rd2_edge, rd2_stop;
  logic [15:0] rd2_tt;
  phys_t       rd2_src [4];
  phys_t       rd2_dst;
  logic [2:0]  rd2_hit [4];                      // source k matches wb / wb1 / wb2 (d = 3, 4, 5)

  logic        op_valid, op_wr, op_edge, op_stop;
  logic [15:0] op_tt;
  phys_t       op_src [4];
  phys_t       op_dst;
  lanes_t      op_opnd [4];
  logic        op_hit [4];                       // source k matches wb (d = 2)

  logic        ex_valid, ex_wr, ex_edge, ex_stop;
  logic [15:0] ex_tt [TT_COPIES];
  phys_t       ex_dst;
  lanes_t      ex_opnd [4];
  logic        ex_hit [4];                       // source k matches wb (d = 1)

  logic        wb_valid, wb_wr, wb_edge, wb_stop;
  phys_t       wb_dst;
  lanes_t      wb_y;

  logic        wb1_wr, wb2_wr;                   // the two writes before the one in WB
  phys_t       wb1_dst, wb2_dst;
  lanes_t      wb1_y, wb2_y;

  // ============================================================================================
  // DEC1 and DEC2: the bank rule, in two halves, and the bank check
  // ============================================================================================
  ffcmp_t dec1_scmp [4];
  ffcmp_t dec1_dcmp;
  logic   dec1_bad_bank;
  phys_t  dec2_psrc [4];
  phys_t  dec2_pdst;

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

  // ============================================================================================
  // State memory: 4 banks. Bank k's read port serves source k (or the host while idle); its
  // write port takes WB's result when WB writes into bank k (or a host write while idle).
  // ============================================================================================
  phys_t            host_row;
  lanes_t           bk_rdata [NB];               // valid in RD2 (bank SRAM output register)
  logic [1:0]       host_bk_q [2];               // the bank a host read went to, 1 and 2 clocks ago

  assign host_row = phys_row(row_addr, cfg_ff_base, bank);

  for (genvar b = 0; b < NB; b++) begin : g_bank
    logic           we;
    logic [BAW-1:0] waddr, raddr;
    lanes_t         wdata;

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

    lanesim_sdp_ram #(.WIDTH(LANES), .DEPTH(1 << BAW), .OUT_REG(1'b1)) u_bank (
      .clk  (clk),
      .we   (we),
      .waddr(waddr),
      .wdata(wdata),
      .re   (1'b1),
      .raddr(raddr),
      .rdata(bk_rdata[b])
    );
  end

  assign row_rdata = bk_rdata[host_bk_q[1]];

  // ============================================================================================
  // Forwarding and the lane bank
  // ============================================================================================
  lanes_t rd2_fwd [4];                           // RD2: RAM output, or wb / wb1 / wb2
  lanes_t op_fwd  [4];                           // OP: the above, or wb
  lanes_t opnd    [4];                           // EX: the above, or wb
  lanes_t y;
  logic [2:0] rd1_hit [4];
  logic       rd2_hit2 [4], op_hit1 [4];

  always_comb begin
    for (int k = 0; k < 4; k++) begin
      // compares, one stage ahead of the mux they select
      rd1_hit[k][0] = FWD[2] && ex_valid && ex_wr && ex_dst  == rd1_src[k];   // d = 3
      rd1_hit[k][1] = FWD[3] && wb_valid && wb_wr && wb_dst  == rd1_src[k];   // d = 4
      rd1_hit[k][2] = FWD[4] && wb1_wr            && wb1_dst == rd1_src[k];   // d = 5
      rd2_hit2[k]   = FWD[1] && ex_valid && ex_wr && ex_dst  == rd2_src[k];   // d = 2
      op_hit1[k]    = FWD[0] && ex_valid && ex_wr && ex_dst  == op_src[k];    // d = 1

      // RD2: the youngest of wb, wb1, wb2 that matches, else the RAM
      if      (rd2_hit[k][0]) rd2_fwd[k] = wb_y;
      else if (rd2_hit[k][1]) rd2_fwd[k] = wb1_y;
      else if (rd2_hit[k][2]) rd2_fwd[k] = wb2_y;
      else                    rd2_fwd[k] = bk_rdata[k];
      // OP and EX: one 2:1 mux each
      op_fwd[k] = op_hit[k] ? wb_y : op_opnd[k];
      opnd[k]   = ex_hit[k] ? wb_y : ex_opnd[k];
    end
    for (int i = 0; i < LANES; i++)
      y[i] = ex_tt[i / GROUP][{opnd[3][i], opnd[2][i], opnd[1][i], opnd[0][i]}];
  end

  // ============================================================================================
  // Datapath registers (no reset: they only matter when the matching valid bit is set)
  // ============================================================================================
  always_ff @(posedge clk) begin
    dec1_tt  <= if2_ir.tt;
    dec1_src <= '{if2_ir.src0, if2_ir.src1, if2_ir.src2, if2_ir.src3};
    dec1_dst <= if2_ir.dst;

    dec2_tt   <= dec1_tt;
    dec2_src  <= dec1_src;
    dec2_dst  <= dec1_dst;
    dec2_scmp <= dec1_scmp;
    dec2_dcmp <= dec1_dcmp;

    rd1_tt   <= dec2_tt;
    rd1_src  <= dec2_psrc;
    rd1_dst  <= dec2_pdst;

    rd2_tt   <= rd1_tt;
    rd2_src  <= rd1_src;
    rd2_dst  <= rd1_dst;
    rd2_hit  <= rd1_hit;

    op_tt    <= rd2_tt;
    op_src   <= rd2_src;
    op_dst   <= rd2_dst;
    op_opnd  <= rd2_fwd;
    op_hit   <= rd2_hit2;

    ex_dst   <= op_dst;
    ex_opnd  <= op_fwd;
    ex_hit   <= op_hit1;

    wb_dst   <= ex_dst;
    wb_y     <= y;
    wb1_dst  <= wb_dst;
    wb1_y    <= wb_y;
    wb2_dst  <= wb1_dst;
    wb2_y    <= wb1_y;
  end

  // The truth table into EX as TT_COPIES registers (see v1), kept apart in synthesis.
  for (genvar c = 0; c < TT_COPIES; c++) begin : g_tt
    (* keep = "true", dont_touch = "true", equivalent_register_removal = "no" *) logic [15:0] q;
    always_ff @(posedge clk) q <= op_tt;
    assign ex_tt[c] = q;
  end

  // ============================================================================================
  // Control
  // ============================================================================================
  always_ff @(posedge clk) begin
    if (!busy)
      for (int v = 0; v < 32; v++) begin
        gt_hi_tab[v] <= 5'(v) >  cfg_ff_base[AW-1:5];
        eq_hi_tab[v] <= 5'(v) == cfg_ff_base[AW-1:5];
        ge_lo_tab[v] <= 5'(v) >= cfg_ff_base[4:0];
      end
  end

  // The cycle counter goes up by one at each EDGE, at least 10 clocks apart, so its next value is
  // worked out ahead, one byte per clock (4 clocks), instead of with a 32-bit adder in front of it.
  logic [8:0]  cycles_n0;
  logic [16:0] cycles_n1;
  logic [24:0] cycles_n2;
  logic [31:0] cycles_next;
  always_ff @(posedge clk) begin
    cycles_n0   <= {1'b0, cycles[7:0]} + 9'd1;
    cycles_n1   <= {{1'b0, cycles[15:8]}  + 9'(cycles_n0[8]), cycles_n0[7:0]};
    cycles_n2   <= {{1'b0, cycles[23:16]} + 9'(cycles_n1[16]), cycles_n1[15:0]};
    cycles_next <= {cycles[31:24] + 8'(cycles_n2[24]), cycles_n2[23:0]};
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy      <= 1'b0;
      done      <= 1'b0;
      error     <= 1'b0;
      bank      <= 1'b0;
      cycles    <= '0;
      fetching  <= 1'b0;
      pc        <= '0;
      pc_last   <= 1'b0;
      {if1_valid, if1_last, if2_valid, if2_last} <= '0;
      {dec1_valid, dec1_wr, dec1_edge, dec1_stop, dec1_unknown} <= '0;
      {dec2_valid, dec2_wr, dec2_edge, dec2_stop, dec2_bad_bank} <= '0;
      {rd1_valid,  rd1_wr,  rd1_edge,  rd1_stop}  <= '0;
      {rd2_valid,  rd2_wr,  rd2_edge,  rd2_stop}  <= '0;
      {op_valid,   op_wr,   op_edge,   op_stop}   <= '0;
      {ex_valid,   ex_wr,   ex_edge,   ex_stop}   <= '0;
      {wb_valid,   wb_wr,   wb_edge,   wb_stop}   <= '0;
      wb1_wr    <= 1'b0;
      wb2_wr    <= 1'b0;
      host_bk_q <= '{2'd0, 2'd0};
    end else begin
      done <= 1'b0;

      // PC -> IF1 -> IF2
      if (!busy && start) begin
        busy      <= 1'b1;
        fetching  <= 1'b1;
        pc        <= '0;
        pc_last   <= (PROG_DEPTH == 1);
        if1_valid <= 1'b0;
        if2_valid <= 1'b0;
      end else begin
        if1_valid <= fetching && !kill;
        if1_last  <= pc_last;
        if2_valid <= if1_valid && !kill;
        if2_last  <= if1_last;
        if (fetching) begin
          if (pc_last) fetching <= 1'b0;
          else begin
            pc      <= pc + 1'b1;
            pc_last <= (pc == PAW'(PROG_DEPTH - 2));
          end
        end
        if (kill) fetching <= 1'b0;
      end

      // IF2 -> DEC1
      dec1_valid <= if2_valid;
      dec1_wr    <= if2_valid && if2_lut;
      dec1_edge  <= if2_valid && if2_edge;
      dec1_stop  <= if2_valid && if2_last && !if2_edge;
      dec1_unknown <= if2_valid && !if2_known;
      if (dec1_unknown) error <= 1'b1;                 // unknown opcode: run as a NOP, flag it

      // DEC1 -> DEC2
      {dec2_valid, dec2_wr, dec2_edge, dec2_stop} <= {dec1_valid, dec1_wr, dec1_edge, dec1_stop};
      dec2_bad_bank <= dec1_valid && dec1_wr && dec1_bad_bank;
      if (dec2_bad_bank) error <= 1'b1;                // a source outside its bank

      // DEC2 -> RD1 -> RD2 -> OP -> EX -> WB
      {rd1_valid, rd1_wr, rd1_edge, rd1_stop} <= {dec2_valid, dec2_wr, dec2_edge, dec2_stop};
      {rd2_valid, rd2_wr, rd2_edge, rd2_stop} <= {rd1_valid,  rd1_wr,  rd1_edge,  rd1_stop};
      {op_valid,  op_wr,  op_edge,  op_stop}  <= {rd2_valid,  rd2_wr,  rd2_edge,  rd2_stop};
      {ex_valid,  ex_wr,  ex_edge,  ex_stop}  <= {op_valid,   op_wr,   op_edge,   op_stop};
      {wb_valid,  wb_wr,  wb_edge,  wb_stop}  <= {ex_valid,   ex_wr,   ex_edge,   ex_stop};
      wb1_wr <= wb_valid && wb_wr;
      wb2_wr <= wb1_wr;

      if (wb_valid && wb_edge) begin
        bank   <= ~bank;
        busy   <= 1'b0;
        done   <= 1'b1;
        cycles <= cycles_next;
      end else if (wb_valid && wb_stop) begin
        error  <= 1'b1;
        busy   <= 1'b0;
        done   <= 1'b1;
      end

      host_bk_q <= '{bank_of(host_row), host_bk_q[0]};
    end
  end

  logic [1:0] re_pipe;
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) re_pipe <= '0;
    else        re_pipe <= {re_pipe[0], row_re && !busy};
  end
  assign row_rvalid = re_pipe[1];

endmodule
