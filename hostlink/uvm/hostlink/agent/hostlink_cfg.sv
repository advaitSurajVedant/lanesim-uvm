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
  int unsigned tiles     = 16;     // TILES of the cluster: a higher tile number is an error

  function new(string name = "hostlink_cfg");
    super.new(name);
  endfunction
endclass
