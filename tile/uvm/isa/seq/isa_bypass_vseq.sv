// isa_bypass_test: directed hazards
class isa_bypass_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_bypass_vseq)
  function new(string name = "isa_bypass_vseq");
    super.new(name);
  endfunction

  // One writer, d - 1 slots of filler (NOPs or unrelated LUTs), one reader in source slot k.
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
    run_prog(p, 2);
  endtask

  // All four sources read results 1, 2, 3 and 4 slots old, in every rotation: source j reads
  // writer (j + rot) % 4, which writes a row in bank j.
  task all_four(int rot);
    isa_prog p = small_prog($sformatf("four_sources_rot%0d", rot));
    row_t    s [4];
    ins(s);
    for (int w = 0; w < 4; w++)
      p.lut(tt_xor(w, (w + 1) % 4), s[0], s[1], s[2], s[3], comb((w - rot + 4) % 4, 2));
    for (int j = 0; j < 4; j++) s[j] = comb(j, 2);
    p.lut(16'h6996, s[0], s[1], s[2], s[3], comb(0, 3));
    p.edge_();
    p.make_map();
    run_prog(p, 2);
  endtask

  // The same row written more than once in the 5 slots before a read: the youngest write must
  // win. mask bit 4 is 5 slots before the reader, bit 0 the slot just before it.
  task priority_(int mask);
    isa_prog p = small_prog($sformatf("youngest_wins_%05b", mask));
    for (int w = 0; w < 5; w++) begin
      if (mask[4 - w]) p.lut(tt_xor(w % 4, w % 4), in_row(0), in_row(1), in_row(2), in_row(3),
                            comb(0, 4));
      else             p.nop();
    end
    p.lut(16'haaaa, comb(0, 4), zero(1), zero(2), zero(3), comb(1, 4));
    p.edge_();
    p.make_map();
    run_prog(p, 2);
  endtask

  // A chain: LUT i reads LUT i-1 (distance 1) in source slot i % 4 and LUT i-2 (distance 2)
  // in slot (i + 3) % 4, so LUT i writes bank (i + 1) % 4 and the result goes round all four
  // sources.
  task chain(int len);
    isa_prog p = small_prog($sformatf("chain_%0d", len));
    row_t    s [4];
    row_t    prev, prev2;
    ins(s);
    prev  = comb(1, 5);
    prev2 = in_row(0);
    p.lut(16'h6996, s[0], s[1], s[2], s[3], prev);
    for (int i = 1; i < len; i++) begin
      row_t d;
      ins(s, i % 2);
      s[i % 4]       = prev;                                  // in bank i % 4
      s[(i + 3) % 4] = prev2;                                 // in bank (i - 1) % 4
      d              = comb((i + 1) % 4, 5 + (i / 4) % 3);
      p.lut(16'h9669 ^ 16'(i), s[0], s[1], s[2], s[3], d);
      prev2 = prev;
      prev  = d;
    end
    p.edge_();
    p.make_map();
    run_prog(p, 2);
  endtask

  // Flip-flops: the pair's next row is in flight; the current row of the same pair is not.
  // Forwarding compares physical rows, so (48, nb=0) must NOT pick up the write to (48, nb=1).
  // (Both rows of a pair are in one bank, so one LUT cannot read both.)
  task ff_pair();
    isa_prog p = small_prog("ff_next_vs_current");
    p.lut(16'h6996, in_row(0), in_row(1), in_row(2), in_row(3), ff(0, 1));         // next ff48
    p.lut(tt_xor(0, 1), ff(0, 1), in_row(1), zero(2), zero(3), comb(0, 6));        // next, d = 1
    p.lut(16'haaaa, ff(0, 0), zero(1), zero(2), zero(3), comb(1, 6));             // current, d = 2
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
    p.lut(16'h6996, comb(0, 7), in_row(1), ff(2, 0), zero(3), ff(0, 1));           // writes next ff48
    p.edge_();                                                                     // at distance 1
    p.make_map();
    run_prog(p, 5);
  endtask

  task body();
    for (int d = 1; d <= 7; d++)
      for (int k = 0; k < 4; k++) begin
        distance(d, k, 1'b0);
        distance(d, k, 1'b1);
      end
    for (int r = 0; r < 4; r++) all_four(r);
    for (int m = 1; m < 32; m++) priority_(m);
    chain(2);
    chain(5);
    chain(30);
    ff_pair();
    edge_behind_write();
  endtask
endclass
