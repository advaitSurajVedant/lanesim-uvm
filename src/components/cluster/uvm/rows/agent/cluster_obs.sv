// One thing the monitor saw on the cluster's ports.
class cluster_obs extends uvm_object;
  `uvm_object_utils(cluster_obs)
  obs_kind_e      kind;
  longint unsigned at;                // the clock edge, counted from time 0 (O_LOAD, O_RESET, O_TILE_*)
  load_sel_e      sel;                // O_LOAD
  tile_t          tile;               // O_LOAD, O_ROW_WRITE, O_ROW_READ, O_TILE_*
  logic [AW-1:0]  addr;               // O_LOAD, O_TILE_PROG; O_TILE_FF: the new first flip-flop row
  logic [LW-1:0]  word;               // O_LOAD, O_TILE_PROG
  xchg_load_t     entry;              // O_LOAD of LOAD_XCHG: the entry's fields, unpacked from word
  row_t           field;              // O_ROW_WRITE, O_ROW_READ
  row_val_t       value;              // O_ROW_WRITE, O_ROW_READ
  bit             answered;           // O_ROW_READ: row_rvalid came HOST_RD_LAT clocks after row_re
  int unsigned    clocks;             // O_RUN: clocks of busy
  logic           error;              // O_RUN: error after the run
  int unsigned    cycles;             // O_RUN: cycles after the run

  function new(string name = "cluster_obs");
    super.new(name);
  endfunction
endclass
