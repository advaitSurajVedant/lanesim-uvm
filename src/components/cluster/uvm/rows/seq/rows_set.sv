// rows_set: what one stretch of runs uses: a program per tile and an exchange table.
//
// The programs come from the tile's generator (isa_prog). The table keeps the two table rules
// of src/components/cluster/README.md: no entry reads a row that another entry writes, and no two entries write
// the same row. Rows are taken from the rows every program reads back after a run (check_fields),
// never a constant row, so every copied row is checked.
class rows_set;
  string       name = "set";
  isa_prog     progs [TILES];
  xchg_entry_t entries[$];

  // Where each tile's rows go: sources and destinations are disjoint.
  typedef struct { int tile; row_t field; } trow_t;
  trow_t src_pool [TILES][$];
  trow_t dst_pool [TILES][$];

  // Random programs with the tile generator's own knobs; ff_base_min raises every flip-flop base
  // (a high base leaves more plain rows, for long tables). ff_low >= 0 (0, 2, 4 or 6): every
  // tile's flip-flop base is random and even from 16 to ROWS - 18 (1,006 at AW = 10), with bits
  // 2:0 equal to ff_low.
  function void random_progs(int unsigned ff_base_min = 0, int ff_low = -1);
    foreach (progs[k]) begin
      progs[k] = new();
      progs[k].name = $sformatf("%s.tile%0d", name, k);
      if (ff_low >= 0) progs[k].ff_set = 8 * $urandom_range(2, ROWS / 8 - 3) + ff_low;
      if (!progs[k].randomize() with { ff_base >= ff_base_min; })
        `uvm_fatal("RAND", "could not randomize a program")
      progs[k].build();
    end
  endfunction

  // Split every tile's rows (above the constants) into sources (about 1 in src_share) and
  // destinations, in random order.
  function void make_pools(int unsigned src_share = 4);
    foreach (progs[k]) begin
      trow_t rows[$];
      src_pool[k].delete();
      dst_pool[k].delete();
      foreach (progs[k].check_fields[i])
        if (progs[k].check_fields[i].addr >= 8) rows.push_back('{k, progs[k].check_fields[i]});
      rows.shuffle();
      foreach (rows[i])
        if (i % src_share == 0) src_pool[k].push_back(rows[i]);
        else dst_pool[k].push_back(rows[i]);
    end
  endfunction

  function bit add(int src_tile, int dst_tile);
    xchg_entry_t e;
    trow_t       s, d;
    if (src_pool[src_tile].size() == 0 || dst_pool[dst_tile].size() == 0) return 1'b0;
    s = src_pool[src_tile][$urandom_range(0, src_pool[src_tile].size() - 1)];
    d = dst_pool[dst_tile].pop_front();
    e.src_tile = TW'(s.tile);
    e.src_row  = s.field;
    e.dst_tile = TW'(d.tile);
    e.dst_row  = d.field;
    entries.push_back(e);
    return 1'b1;
  endfunction

  // n entries between random tiles (fewer if the rows run out).
  function void random_table(int unsigned n);
    entries.delete();
    make_pools(n >= 512 ? 8 : 4);
    for (int unsigned i = 0, tries = 0; i < n && tries < 4 * n + 16; tries++)
      if (add($urandom_range(0, TILES - 1), $urandom_range(0, TILES - 1))) i++;
  endfunction

  // n entries between tiles a and b that turn round after 1 to XCHG_LAG + 1 entries in one
  // direction: every turn makes the next read wait for writes still on their way to its tile,
  // up to XCHG_LAG clocks.
  function void alternating_table(int unsigned n, int a, int b);
    int dir = 0;
    entries.delete();
    make_pools();
    while (entries.size() < n) begin
      int unsigned run = $urandom_range(1, XCHG_LAG + 1);
      repeat (run) if (!add(dir ? b : a, dir ? a : b)) return;
      dir = !dir;
    end
  endfunction

  function string summary();
    string s = $sformatf("%s: %0d table entries;", name, entries.size());
    foreach (progs[k]) s = {s, $sformatf(" tile %0d %0d words (ff_base %0d)", k,
                                         progs[k].words.size(), progs[k].ff_base)};
    return s;
  endfunction
endclass
