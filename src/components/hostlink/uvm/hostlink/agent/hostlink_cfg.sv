// The environment's knobs and the interface, shared by every agent. A test sets the knobs from
// plusargs; a sequence may change them between phases.
class hostlink_cfg extends uvm_object;
  `uvm_object_utils(hostlink_cfg)
  virtual hostlink_if vif;

  // result agent: how the host stalls rsp_ready
  int unsigned p_stall   = 0;      // % chance per clock that a stall starts
  int unsigned stall_min = 1;      // its length in host clocks
  int unsigned stall_max = 8;

  // cluster model
  int unsigned run_min   = 1;      // clocks busy is high after start
  int unsigned run_max   = 20;
  int unsigned tiles     = 1 << TILE_W;   // TILES of the cluster: a higher tile number is an error
  // error goes high during the run whose cycles count (since the cluster's reset) is in this list
  int unsigned err_cycles[$];
  // 1: rst_n resets the cluster too. 0: the cluster has its own reset and keeps running, busy,
  // error, cycles and the reads in flight over the hostlink's reset
  bit          cluster_reset = 1'b1;
  // the value the cluster's cycles count takes at the cluster's reset (and at time 0). The
  // cluster counts from 0; legal stimulus at this level may put any value on the cycles input
  logic [31:0] cycles_at_reset = '0;

  function new(string name = "hostlink_cfg");
    super.new(name);
  endfunction
endclass
