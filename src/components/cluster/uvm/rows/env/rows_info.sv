// What the model saw in one observation, for coverage: the load, the row access or the run.
class rows_info extends uvm_object;
  `uvm_object_utils(rows_info)
  obs_kind_e   kind;
  load_sel_e   sel;
  bit          xchg_above;             // O_LOAD of LOAD_XCHG: a field had a bit set above what is used
  int unsigned tile;                   // O_LOAD, O_ROW_*: TILES for a tile at or above TILES
  int unsigned lens [TILES];           // O_RUN: instructions each tile ran
  int unsigned x_len;                  // O_RUN: table length
  int unsigned srcs[$], dsts[$];       // O_RUN: tiles of every entry copied
  int unsigned bursts[$];              // O_RUN: length of every run of stalls
  int unsigned stalls;
  int unsigned clocks;
  bit          causes [N_CAUSES];      // error causes this observation raised

  function new(string name = "rows_info");
    super.new(name);
    foreach (causes[i]) causes[i] = 1'b0;
  endfunction
endclass
