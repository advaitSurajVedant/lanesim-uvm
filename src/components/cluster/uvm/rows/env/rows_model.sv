// rows_model: what the cluster must do, from src/components/cluster/README.md. One instruction-set model per
// tile (isa_model, the model the tile itself is checked against, compiled in from
// src/components/tile/uvm/isa/env/isa_model.sv), the exchange table, and the copy of every entry.
//
// A run: every tile runs its program; then entries 0 to len - 1 are copied in order. The run
// takes L + 9 + X + S + RUN_C clocks of busy. S is worked out by count_stalls() from the rule
// alone: a row is written XCHG_LAG clocks after it is read, and a read waits while a write to
// its tile lands in the same clock.
class rows_model;
  isa_model      t [TILES];
  logic [AW-1:0] ff_base [TILES];
  xchg_entry_t   table_ [XCHG_DEPTH];
  int unsigned   len    = 0;
  bit            error  = 1'b0;
  int unsigned   cycles = 0;
  rows_info      info;                 // what the last call saw, for coverage

  function new();
    foreach (t[k]) begin
      t[k] = new();
      ff_base[k] = '0;
    end
    foreach (table_[i]) table_[i] = '0;
    info = new();
  endfunction

  function bit tile_ok(tile_t k);
    return int'(k) < TILES;
  endfunction

  function void flag(error_cause_e e);
    error = 1'b1;
    info.causes[e] = 1'b1;
  endfunction

  // Reset clears the registers; the RAMs (programs, rows, the table) keep their contents.
  function void reset();
    foreach (t[k]) begin
      t[k].bank   = 1'b0;
      t[k].error  = 1'b0;
      t[k].cycles = 0;
      ff_base[k]  = '0;
    end
    len    = 0;
    error  = 1'b0;
    cycles = 0;
  endfunction

  // e: the fields of a LOAD_XCHG word. The cluster keeps the low TW bits of each tile and the low
  // RW bits of each row field; a bit above them changes nothing.
  function void load(load_sel_e sel, tile_t k, logic [AW-1:0] addr, logic [LW-1:0] word,
                     xchg_load_t e);
    case (sel)
      LOAD_PROG:     if (tile_ok(k)) t[k].prog[addr] = instr_t'(word[IW-1:0]);
                     else flag(E_LOAD_TILE);
      LOAD_FF_BASE:  if (tile_ok(k)) ff_base[k] = word[AW-1:0];
                     else flag(E_LOAD_TILE);
      LOAD_XCHG: begin
        xchg_entry_t x;
        x.src_tile = e.src_tile[TW-1:0];
        x.src_row  = e.src_row[RW-1:0];
        x.dst_tile = e.dst_tile[TW-1:0];
        x.dst_row  = e.dst_row[RW-1:0];
        table_[addr] = x;
        info.xchg_above = (e.src_tile >> TW) != 0 || (e.src_row >> RW) != 0 ||
                          (e.dst_tile >> TW) != 0 || (e.dst_row >> RW) != 0;
      end
      LOAD_XCHG_LEN: if (int'(word[XLW-1:0]) <= XCHG_DEPTH) len = int'(word[XLW-1:0]);
                     else flag(E_LEN);
    endcase
  endfunction

  function void write(tile_t k, row_t f, row_val_t v);
    if (!tile_ok(k)) flag(E_ROW_TILE);
    else t[k].rows[t[k].phys(f, ff_base[k])] = v;
  endfunction

  // Returns 1 if the cluster must answer the read (it answers every read); v is the row, 0 for a
  // tile at or above TILES.
  function bit read(tile_t k, row_t f, output row_val_t v);
    if (!tile_ok(k)) begin
      flag(E_ROW_TILE);
      v = '0;
      return 1'b1;
    end
    v = t[k].rows[t[k].phys(f, ff_base[k])];
    return 1'b1;
  endfunction

  // One run. Returns the clocks of busy it must take.
  function int unsigned run();
    int unsigned longest = 0;
    xchg_entry_t es[$];
    foreach (t[k]) begin
      bit was = t[k].error;
      int unsigned n = t[k].run(ff_base[k]);
      info.lens[k] = n;
      if (n > longest) longest = n;
      if (t[k].error && !was) flag(E_TILE);
      if (t[k].error) error = 1'b1;
    end
    for (int i = 0; i < int'(len); i++) begin
      xchg_entry_t e = table_[i];
      es.push_back(e);
      if (!tile_ok(e.src_tile) || !tile_ok(e.dst_tile)) begin
        flag(E_XCHG_TILE);
        continue;
      end
      info.srcs.push_back(int'(e.src_tile));
      info.dsts.push_back(int'(e.dst_tile));
      t[e.dst_tile].rows[t[e.dst_tile].phys(e.dst_row, ff_base[e.dst_tile])] =
        t[e.src_tile].rows[t[e.src_tile].phys(e.src_row, ff_base[e.src_tile])];
    end
    info.x_len  = len;
    info.stalls = count_stalls(es, info.bursts);
    cycles++;
    return longest + 9 + len + info.stalls + RUN_C;
  endfunction
endclass
