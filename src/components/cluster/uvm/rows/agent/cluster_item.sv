// One host operation on the cluster, sent by a sequence to the driver.
class cluster_item extends uvm_sequence_item;
  `uvm_object_utils(cluster_item)
  item_kind_e     kind;
  // C_LOAD: one load word each
  load_sel_e      sels[$];
  tile_t          load_tiles[$];
  logic [AW-1:0]  addrs[$];
  logic [LW-1:0]  words[$];           // every kind but LOAD_XCHG
  xchg_load_t     entries[$];         // LOAD_XCHG: the entry's fields; the driver packs the word
  // C_WRITE, C_READ: one row each, of any tile
  tile_t          tiles[$];
  row_t           fields[$];
  row_val_t       values[$];          // C_WRITE
  bit             then_run;           // C_WRITE: start a run in the clock after the last write

  function new(string name = "cluster_item");
    super.new(name);
  endfunction

  function void do_copy(uvm_object rhs);
    cluster_item r;
    super.do_copy(rhs);
    $cast(r, rhs);
    kind = r.kind; sels = r.sels; load_tiles = r.load_tiles; addrs = r.addrs; words = r.words;
    entries = r.entries;
    tiles = r.tiles; fields = r.fields; values = r.values; then_run = r.then_run;
  endfunction

  function void add_load(load_sel_e sel, int tile, int addr, logic [LW-1:0] word);
    sels.push_back(sel); load_tiles.push_back(TW'(tile)); addrs.push_back(AW'(addr));
    words.push_back(word); entries.push_back('0);
  endfunction

  // A LOAD_XCHG of entry e at table address addr.
  function void add_entry(int addr, xchg_load_t e);
    sels.push_back(LOAD_XCHG); load_tiles.push_back('0); addrs.push_back(AW'(addr));
    words.push_back('0); entries.push_back(e);
  endfunction

  function void add_row(int tile, row_t field, row_val_t value = '0);
    tiles.push_back(TW'(tile)); fields.push_back(field); values.push_back(value);
  endfunction

  function string convert2string();
    case (kind)
      C_LOAD:  return $sformatf("LOAD %0d words", words.size());
      C_WRITE: return $sformatf("WRITE %0d rows%s", fields.size(), then_run ? ", then RUN" : "");
      C_READ:  return $sformatf("READ %0d rows", fields.size());
      C_RUN:   return "RUN";
      C_RESET: return "RESET";
    endcase
    return "?";
  endfunction
endclass
