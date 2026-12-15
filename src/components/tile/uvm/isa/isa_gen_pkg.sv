// isa_gen_pkg: random and hand-written tile programs for the instruction-level tests.
//
// A compiled design only exercises the patterns its compiler happens to produce. The programs
// here are made to hit what the tile has to get right: reads MIN_DIST to 7 slots after a write,
// from every source slot, flip-flop pairs on both banks, NOPs in between, rows written twice,
// programs with no EDGE, unknown opcodes, and (knob p_close) reads closer than MIN_DIST.
//
// MIN_DIST is the tile's: build with +define+TILE_MIN_DIST=n to test a tile built with n. A
// program is legal when every read comes at least MIN_DIST slots after the write it needs.
//
// The row map of a generated program mirrors what the compiler produces:
//
//   rows 0 .. 7               constants: row 2b is 0 and row 2b + 1 is 1, in bank b
//   rows 8 .. 8+n_in-1        inputs: the host writes them before every run
//   rows .. ff_base-1         LUT results ("comb rows")
//   ff_base + 2k, k < n_ff    flip-flop pairs: LUTs write (addr, nb = 1), read either bank
//
// Every program keeps the tile's bank rule: source k of every LUT is a row in bank k
// (addr[2:1] == k). src/components/tile/README.md defines the rule.
//
// Everything is plain SystemVerilog (no UVM), so any testbench can use it; the UVM sequences do.
`ifndef TILE_MIN_DIST
  `define TILE_MIN_DIST tile_pkg::DEFAULT_MIN_DIST
`endif

package isa_gen_pkg;
  import tile_pkg::*;

  localparam int LANES    = DEFAULT_LANES;
  localparam int MIN_DIST = `TILE_MIN_DIST;     // the tile's MIN_DIST
  // Programs of a walk of cfg_ff_base through both compare halves (isa_random_vseq, ff_walk): one
  // per value of the high half, and one more. 33 at AW = 10.
  localparam int FF_WALK_PROGS = (1 << CMP_HI_W) + 1;
  typedef logic [LANES-1:0] row_val_t;

  function automatic row_t fld(int addr, bit nb = 1'b0);
    row_t r;
    r.addr = AW'(addr);
    r.nb   = nb;
    return r;
  endfunction

  function automatic instr_t mk_lut(logic [15:0] tt, row_t s0, row_t s1, row_t s2, row_t s3,
                                    row_t dst);
    instr_t w;
    w.op = OP_LUT; w.tt = tt;
    w.src0 = s0; w.src1 = s1; w.src2 = s2; w.src3 = s3; w.dst = dst;
    return w;
  endfunction

  function automatic instr_t mk_op(op_e op);
    instr_t w = '0;
    w.op = op;
    return w;
  endfunction

  function automatic string disasm(instr_t w);
    case (w.op)
      OP_NOP:  return "NOP";
      OP_EDGE: return "EDGE";
      OP_LUT:  return $sformatf("LUT %04h %0d%s %0d%s %0d%s %0d%s -> %0d%s", w.tt,
                 w.src0.addr, w.src0.nb ? "n" : "", w.src1.addr, w.src1.nb ? "n" : "",
                 w.src2.addr, w.src2.nb ? "n" : "", w.src3.addr, w.src3.nb ? "n" : "",
                 w.dst.addr, w.dst.nb ? "n" : "");
      default: return $sformatf("op %0h (unknown)", w.op);
    endcase
  endfunction

  // ==========================================================================================
  // isa_prog: one program, its row map, and the knobs that shaped it
  // ==========================================================================================
  class isa_prog;
    // ---- knobs (randomized, then build() uses them) ----
    rand int unsigned n_slots;      // instructions before EDGE (LUTs and NOPs)
    rand int unsigned p_hazard;     // % of sources that read a recent result
    rand int unsigned p_nop;        // % of slots that are NOPs
    rand int unsigned p_ff_dst;     // % of LUTs that write a flip-flop's next value
    rand int unsigned ff_base;      // first flip-flop row
    rand int unsigned n_ff;         // flip-flop pairs
    rand int unsigned n_in;         // input rows
    int unsigned      p_close = 0;  // % of sources that read a result fewer than MIN_DIST slots old
    // ff_set >= 0: ff_base is ff_set, which must be even and from 16 to ROWS - 2 (comb rows in
    // every bank below it; n_ff shrinks so the pairs fit above). -1: one of 48, 200, ROWS - 24
    // (1000 at AW = 10: the top of the rows, in their upper half at every AW).
    int               ff_set  = -1;

    constraint c_size   { n_slots inside {[1:120]};
                          n_slots dist { [1:8] :/ 2, [9:60] :/ 6, [61:120] :/ 2 }; }
    constraint c_mix    { p_hazard inside {[0:90]}; p_nop inside {[0:30]}; p_ff_dst inside {[0:50]}; }
    constraint c_rows   { if (ff_set < 0) ff_base inside {48, 200, ROWS - 24};   // comb rows in every bank
                          else ff_base == unsigned'(ff_set);
                          n_ff inside {[1:8]};
                          n_in inside {[1:6]};
                          ff_base + 2 * n_ff <= ROWS; }

    // ---- the result ----
    string       name = "prog";
    instr_t      words[$];
    row_t        init_fields[$];    // written once, before the first run
    row_val_t    init_values[$];
    row_t        in_fields[$];      // written before every run
    row_t        check_fields[$];   // read after every run and compared
    bit          has_edge = 1'b1;

    function int unsigned n_const();  return 8;  endfunction
    function int unsigned in_row(int unsigned k);  return n_const() + k;  endfunction
    function int unsigned comb_lo();  return n_const() + n_in;  endfunction
    function int unsigned comb_hi();  return ff_base - 1; endfunction   // inclusive
    function int unsigned ff_row(int unsigned k);  return ff_base + 2 * k; endfunction

    // ---- program text helpers, for hand-written programs ----
    function void lut(logic [15:0] tt, row_t s0, row_t s1, row_t s2, row_t s3, row_t dst);
      words.push_back(mk_lut(tt, s0, s1, s2, s3, dst));
    endfunction
    function void nop(int unsigned n = 1);
      repeat (n) words.push_back(mk_op(OP_NOP));
    endfunction
    function void edge_();
      words.push_back(mk_op(OP_EDGE));
    endfunction

    // The row map: constants, inputs, every comb row and both rows of every flip-flop pair.
    function void make_map();
      init_fields.delete(); init_values.delete(); in_fields.delete(); check_fields.delete();
      for (int unsigned a = 0; a < n_const(); a++) begin
        init_fields.push_back(fld(a)); init_values.push_back(a[0] ? '1 : '0);
      end
      for (int unsigned k = 0; k < n_ff; k++) begin
        init_fields.push_back(fld(ff_row(k), 1'b0)); init_values.push_back(rand_row());
        init_fields.push_back(fld(ff_row(k), 1'b1)); init_values.push_back(rand_row());
      end
      for (int unsigned a = comb_lo(); a <= comb_hi(); a++) begin
        init_fields.push_back(fld(a)); init_values.push_back(rand_row());
      end
      for (int unsigned k = 0; k < n_in; k++) in_fields.push_back(fld(in_row(k)));
      for (int unsigned a = 0; a <= comb_hi(); a++) check_fields.push_back(fld(a));
      for (int unsigned k = 0; k < n_ff; k++) begin
        check_fields.push_back(fld(ff_row(k), 1'b0));
        check_fields.push_back(fld(ff_row(k), 1'b1));
      end
    endfunction

    // ---- random building blocks ----
    static function row_val_t rand_row();
      return {$urandom, $urandom};
    endfunction

    function logic [15:0] rand_tt();
      case ($urandom_range(0, 9))
        0:       return 16'h0000;
        1:       return 16'hffff;
        2:       return 16'haaaa;                     // copy src0
        3:       return 16'h6996;                     // xor of all four
        4:       return 16'h8000;                     // and of all four
        default: return 16'($urandom);
      endcase
    endfunction

    static function int unsigned bank_of(row_t r);
      return int'(r.addr[2:1]);
    endfunction

    // A random source for slot k: a row in bank k.
    function row_t rand_src(int k = 0);
      row_t r;
      repeat (24) begin
        r = rand_src_any();
        if (bank_of(r) == k) return r;
      end
      return fld(2 * k + $urandom_range(0, 1));                               // bank k's constants
    endfunction

    function row_t rand_src_any();
      case ($urandom_range(0, 9))
        0:          return fld($urandom_range(0, n_const() - 1));             // constant
        1, 2:       return fld($urandom_range(in_row(0), in_row(n_in - 1)));  // input
        3, 4, 5:    return fld(ff_row($urandom_range(0, n_ff - 1)), 1'($urandom_range(0, 1)));
        default:    return fld($urandom_range(comb_lo(), comb_hi()));         // comb row
      endcase
    endfunction

    function row_t rand_dst();
      if ($urandom_range(1, 100) <= p_ff_dst)
        return fld(ff_row($urandom_range(0, n_ff - 1)), 1'b1);
      return fld($urandom_range(comb_lo(), comb_hi()));
    endfunction

    // A row the next LUT may read in slot k: r itself, or a constant of bank k if a LUT wrote r
    // fewer than MIN_DIST slots ago.
    function row_t legal(row_t r, int k);
      for (int i = int'(words.size()) - 1; i >= 0 && i > int'(words.size()) - MIN_DIST; i--)
        if (words[i].op == OP_LUT && words[i].dst == r) return fld(2 * k + $urandom_range(0, 1));
      return r;
    endfunction

    // A source for slot k that reads the result written d slots ago, if that slot is a LUT that
    // wrote a row in bank k. d is MIN_DIST to 7, weighted towards the short distances.
    function row_t recent_src(int k = 0);
      repeat (6) begin
        int unsigned d;
        int          at;
        do begin
          d = $urandom_range(1, 18);
          d = (d <= 3) ? 1 : (d <= 6) ? 2 : (d <= 9) ? 3 : (d <= 12) ? 4 : (d <= 15) ? 5 :
              (d <= 17) ? 6 : 7;
        end while (d < MIN_DIST);
        at = int'(words.size()) - int'(d);
        if (at >= 0 && words[at].op == OP_LUT && bank_of(words[at].dst) == k)
          return legal(words[at].dst, k);
      end
      return legal(rand_src(k), k);
    endfunction

    // A source for slot k that reads the result written 1 to MIN_DIST - 1 slots ago: a read the
    // tile must flag. Falls back to a legal source if no such LUT wrote a row in bank k.
    function row_t close_src(int k = 0);
      if (MIN_DIST > 1)
        repeat (6) begin
          int unsigned d = $urandom_range(1, MIN_DIST - 1);
          int          at = int'(words.size()) - int'(d);
          if (at >= 0 && words[at].op == OP_LUT && bank_of(words[at].dst) == k)
            return words[at].dst;
        end
      return legal(rand_src(k), k);
    endfunction

    // Build a random program from the knobs.
    function void build();
      words.delete();
      for (int unsigned s = 0; s < n_slots; s++) begin
        if ($urandom_range(1, 100) <= p_nop) begin
          nop();
        end else begin
          row_t src [4];
          for (int k = 0; k < 4; k++)
            if ($urandom_range(1, 100) <= p_close)       src[k] = close_src(k);
            else if ($urandom_range(1, 100) <= p_hazard) src[k] = recent_src(k);
            else                                         src[k] = legal(rand_src(k), k);
          lut(rand_tt(), src[0], src[1], src[2], src[3], rand_dst());
        end
      end
      if (has_edge) edge_();
      make_map();
    endfunction

    // Fill the whole program memory with no EDGE: the tile must stop at the end and flag error.
    function void build_no_edge(int unsigned depth);
      has_edge = 1'b0;
      n_slots  = depth;
      build();
    endfunction

    function string summary();
      int unsigned luts = 0, nops = 0;
      string       ending;
      ending = has_edge ? "EDGE" : "no EDGE";
      foreach (words[i]) begin
        if (words[i].op == OP_LUT) luts++;
        if (words[i].op == OP_NOP) nops++;
      end
      return $sformatf("%s: %0d words (%0d LUT, %0d NOP, %s), ff_base %0d, %0d ff pairs, %0d inputs, hazard %0d%%, close %0d%%",
                       name, words.size(), luts, nops, ending,
                       ff_base, n_ff, n_in, p_hazard, p_close);
    endfunction
  endclass

  // ==========================================================================================
  // Read-after-write distances: what forwarding and the tile's check have to cover
  // ==========================================================================================
  // For each source of each LUT, the distance in slots back to the latest LUT before it that
  // wrote the same logical field (0 = none in this run). Same logical field = same physical row
  // within one run, because the bank is constant until EDGE.
  typedef int raw4_t [4];

  function automatic void raw_distances(const ref instr_t words[$], output raw4_t raw[$]);
    raw.delete();
    foreach (words[j]) begin
      int d4 [4] = '{0, 0, 0, 0};
      if (words[j].op == OP_LUT) begin
        row_t s [4];
        s = '{words[j].src0, words[j].src1, words[j].src2, words[j].src3};
        for (int k = 0; k < 4; k++)
          for (int i = j - 1; i >= 0; i--)
            if (words[i].op == OP_LUT && words[i].dst == s[k]) begin
              d4[k] = j - i;
              break;
            end
      end
      raw.push_back(d4);
    end
  endfunction

  // Sources that read a result fewer than MIN_DIST slots old: reads the tile must flag.
  function automatic int unsigned close_reads(const ref instr_t words[$]);
    raw4_t       raw[$];
    int unsigned n = 0;
    raw_distances(words, raw);
    foreach (raw[j]) for (int k = 0; k < 4; k++) if (raw[j][k] != 0 && raw[j][k] < MIN_DIST) n++;
    return n;
  endfunction

endpackage
