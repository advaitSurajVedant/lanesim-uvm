// What the cycle monitor saw: a reset; every start of the cluster; the load (K0) at the first
// start after a reset; or the rows K2 needs, at that start (cycle 0, the starting rows) and after
// every simulated cycle.
typedef enum { CYC_RESET, CYC_START, CYC_LOAD, CYC_ROWS } lanesim_cycle_kind_e;

class lanesim_cycle_obs extends uvm_object;
  `uvm_object_utils(lanesim_cycle_obs)
  lanesim_cycle_kind_e kind;
  realtime             t;                // when the rows were read
  realtime             t_event;          // the falling cluster_clk edge where start or done was high
  int unsigned         cyc;              // CYC_ROWS: simulated cycles since reset
  // CYC_LOAD
  logic [74:0]         prog[$][$];       // per tile, every word of program memory
  logic [9:0]          ff_base[$];       // per tile
  logic [29:0]         xchg[$];          // every entry of the table
  logic [10:0]         xchg_len;
  // CYC_ROWS: physical rows, key tile * 1024 + row
  logic [63:0]         rows[int unsigned];

  function new(string name = "lanesim_cycle_obs");
    super.new(name);
  endfunction
endclass
