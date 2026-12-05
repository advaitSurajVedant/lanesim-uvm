// rows_error_test: each cause of error on its own, with a reset before each (error is sticky)
class rows_error_vseq extends rows_vseq_base;
  `uvm_object_utils(rows_error_vseq)
  function new(string name = "rows_error_vseq");
    super.new(name);
  endfunction

  function rows_set fresh(string name);
    rows_set s = new();
    s.name = name;
    s.random_progs();
    s.random_table(20);
    return s;
  endfunction

  task body();
    rows_set     s;
    cluster_item it;
    isa_prog     p;

    // A load that names a tile at or above TILES: a program word, then a first flip-flop row.
    do_reset();
    s = fresh("load_bad_tile");
    load(s);
    it = make(C_LOAD);
    it.add_load(LOAD_PROG, TILES, 0, '0);
    it.add_load(LOAD_FF_BASE, MAX_TILES - 1, 0, 'd48);
    send(it);
    run_set(s, 1);

    // A row write and a row read of a tile at or above TILES: the write ignored, the read
    // answered with 0.
    do_reset();
    s = fresh("row_bad_tile");
    load(s);
    it = make(C_WRITE);
    it.add_row(MAX_TILES - 1, fld(8), '1);
    send(it);
    it = make(C_READ);
    it.add_row(0, fld(9));
    it.add_row(TILES, fld(9));
    it.add_row(1, fld(9));
    send(it);
    run_set(s, 1);

    // An exchange entry that names a tile at or above TILES: skipped, the others still copied.
    do_reset();
    s = fresh("xchg_bad_tile");
    s.entries[3].dst_tile = TW'(TILES);
    s.entries[7].src_tile = TW'(MAX_TILES - 1);
    run_set(s, 2);

    // A table length above XCHG_DEPTH: ignored, the length loaded before it stays.
    do_reset();
    s = fresh("len_too_long");
    load(s);
    it = make(C_LOAD);
    it.add_load(LOAD_XCHG_LEN, 0, 0, LW'(XCHG_DEPTH + 1));
    send(it);
    write_inputs(s);
    do_run();
    read_back(s);

    // A tile error, 3 times, each on the next tile: the tile runs a LUT that reads source 1 from
    // memory bank 2. Its result is undefined, so its row is read by nothing, not copied and not
    // compared. Everything else must still hold. The responder raises tile_error at a random
    // clock of the first run, 1 in 13 in its last clock: 3 errors make a hit before the last
    // clock (c_tile_error_in_run) all but certain.
    for (int r = 0; r < 3; r++) begin
      do_reset();
      s = fresh($sformatf("tile_error%0d", r));
      p = s.progs[(r + 1) % TILES];
      p.words.delete();
      p.lut(16'h6996, fld(8), fld(10), fld(12), fld(14), fld(p.comb_lo()));
      p.lut(16'h6996, fld(8), fld(12), fld(12), fld(14), fld(p.comb_hi()));
      p.edge_();
      foreach (p.check_fields[i])
        if (p.check_fields[i] == fld(p.comb_hi())) begin
          p.check_fields.delete(i);
          break;
        end
      s.random_table(10);
      run_set(s, 2);
    end
    do_reset();
  endtask
endclass
