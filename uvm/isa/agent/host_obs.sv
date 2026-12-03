class host_obs extends uvm_object;
  `uvm_object_utils(host_obs)
  obs_kind_e     kind;
  string         tile;               // "v0" or "v1"
  logic [AW-1:0] ff_base;
  int unsigned   addr;               // O_PROG_WRITE
  instr_t        word;               // O_PROG_WRITE
  row_t          field;              // O_ROW_WRITE, O_ROW_READ
  row_val_t      value;              // O_ROW_WRITE, O_ROW_READ
  int unsigned   clocks;             // O_RUN: start to done
  logic          error;              // O_RUN: error flag after the run
  int unsigned   cycles;             // O_RUN: cycle counter after the run

  function new(string name = "host_obs");
    super.new(name);
  endfunction
endclass
