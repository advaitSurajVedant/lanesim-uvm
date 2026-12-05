// isa_bypass_test: directed hazards
class isa_bypass_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_bypass_vseq)
  function new(string name = "isa_bypass_vseq");
    super.new(name);
  endfunction

  // One writer, d - 1 slots of filler (NOPs or unrelated LUTs), one reader in source slot k.
  // Below MIN_DIST the tile must flag the read; MIN_DIST to 5 it forwards; from 6 the row is
  // stored.
  task distance(int d, int k, bit lut_filler);
    isa_prog p = small_prog($sformatf("raw_d%0d_slot%0d_%s", d, k, lut_filler ? "luts" : "nops"));
    row_t    s [4];
    ins(s);
    p.lut(16'h6996, s[0], s[1], s[2], s[3], comb(k, 0));                        // writer
    for (int f = 1; f < d; f++) begin
      if (lut_filler) p.lut(16'h1ee1, in_row(0, f % 2), one(1), in_row(2, (f + 1) % 2), zero(3),
                            comb(f % 4, 1 + f / 4));
      else            p.nop();
    end
    s[k] = comb(k, 0);                                                           // reader
    p.lut(tt_xor(k, (k + 1) % 4), s[0], s[1], s[2], s[3], comb((k + 2) % 4, 6));
    p.edge_();
    p.make_map();
    run_prog_flagged(p, 2);
  endtask

  // All four sources read recent results: four writers, MIN_DIST - 1 NOPs, then source j reads
  // writer (j + rot) % 4, which writes a row in bank j. The distances are MIN_DIST to
  // MIN_DIST + 3, in every rotation.
  task all_four(int rot);
    isa_prog p = small_prog($sformatf("four_sources_rot%0d", rot));
    row_t    s [4];
    ins(s);
    for (int w = 0; w < 4; w++)
      p.lut(tt_xor(w, (w + 1) % 4), s[0], s[1], s[2], s[3], comb((w - rot + 4) % 4, 2));
    p.nop(MIN_DIST - 1);
    for (int j = 0; j < 4; j++) s[j] = comb(j, 2);
    p.lut(16'h6996, s[0], s[1], s[2], s[3], comb(0, 3));
    p.edge_();
    p.make_map();
    run_prog(p, 2);
  endtask

  // The same row written more than once before a read, only at legal distances: the youngest
  // write must win. Bit i of mask is a write MIN_DIST + i slots before the reader, for up to 5
  // distances that reach no further than 7.
  task priority_(int mask, int n_dist);
    isa_prog p = small_prog($sformatf("youngest_wins_%0b", mask));
    for (int dd = MIN_DIST + n_dist - 1; dd >= 1; dd--) begin
      int i = dd - MIN_DIST;
      if (i >= 0 && mask[i]) p.lut(tt_xor(dd % 4, dd % 4), in_row(0), in_row(1), in_row(2),
                                   in_row(3), comb(0, 4));
      else                   p.nop();
    end
    p.lut(16'haaaa, comb(0, 4), zero(1), zero(2), zero(3), comb(1, 4));
    p.edge_();
    p.make_map();
    run_prog(p, 2);
  endtask

  // A chain: LUT i reads LUT i - MIN_DIST and LUT i - MIN_DIST - 1, the closest legal reads.
  // LUT i writes bank (i + 1) % 4, so the two reads are in different slots and the result goes
  // round all four sources.
  task chain(int len);
    isa_prog p = small_prog($sformatf("chain_%0d", len));
    row_t    s [4];
    row_t    out [$];
    for (int i = 0; i < len; i++) begin
      row_t d;
      int   a = i - MIN_DIST, b = i - MIN_DIST - 1;
      ins(s, i % 2);
      if (a >= 0) s[(a + 1) % 4] = out[a];
      if (b >= 0) s[(b + 1) % 4] = out[b];
      d = comb((i + 1) % 4, 5 + (i / 4) % 3);
      p.lut(16'h9669 ^ 16'(i), s[0], s[1], s[2], s[3], d);
      out.push_back(d);
    end
    p.edge_();
    p.make_map();
    run_prog(p, 2);
  endtask

  // Flip-flops: the pair's next row is written; its current row is read 1 slot later. That is a
  // different physical row, so the tile must neither flag the read nor forward the write to it.
  // Then the next row is read at the closest legal distance. (Both rows of a pair are in one
  // bank, so one LUT cannot read both.)
  task ff_pair();
    isa_prog p = small_prog("ff_next_vs_current");
    p.lut(16'h6996, in_row(0), in_row(1), in_row(2), in_row(3), ff(0, 1));         // next ff48
    p.lut(16'haaaa, ff(0, 0), zero(1), zero(2), zero(3), comb(1, 6));             // current, d = 1
    if (MIN_DIST > 2) p.nop(MIN_DIST - 2);
    p.lut(tt_xor(0, 1), ff(0, 1), in_row(1), zero(2), zero(3), comb(0, 6));        // next
    p.lut(tt_xor(0, 1), ff(0, 1), ff(1, 0), zero(2), zero(3), ff(1, 1));           // ff50 <- next ff48 ^ ff50
    p.edge_();
    p.make_map();
    run_prog(p, 4);           // after each EDGE, last run's next value is the current one
  endtask

  // EDGE right behind a write, and a flip-flop read as the very first instruction of the next
  // run: the write must land before the bank flips and be visible as the new current value.
  task edge_behind_write();
    isa_prog p = small_prog("edge_behind_write");
    p.lut(tt_xor(0, 3), ff(0, 0), zero(1), zero(2), in_row(3), comb(0, 7));       // reads ff48 first
    p.nop(MIN_DIST - 1);
    p.lut(16'h6996, comb(0, 7), in_row(1), ff(2, 0), zero(3), ff(0, 1));           // writes next ff48
    p.edge_();                                                                     // at distance 1
    p.make_map();
    run_prog(p, 5);
  endtask

  task body();
    int n_dist = 8 - MIN_DIST > 5 ? 5 : 8 - MIN_DIST;     // priority: distances MIN_DIST..7, at most 5
    for (int d = 1; d <= 7; d++)
      for (int k = 0; k < 4; k++) begin
        distance(d, k, 1'b0);
        distance(d, k, 1'b1);
      end
    for (int r = 0; r < 4; r++) all_four(r);
    for (int m = 1; m < (1 << n_dist); m++) priority_(m, n_dist);
    chain(2);
    chain(5);
    chain(30);
    ff_pair();
    edge_behind_write();
  endtask
endclass
