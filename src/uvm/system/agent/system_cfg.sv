// The controller's knobs and the perf window, shared by the controller, the monitors and the
// sequences. A test sets them from plusargs; a sequence may change them between phases. The
// host's stalls on results are the hostlink result agent's knobs (hostlink_cfg).
class system_cfg extends uvm_object;
  `uvm_object_utils(system_cfg)

  // gaps the controller leaves before a command: % chance per command, and the longest, in host clocks
  int unsigned p_gap   = 0;
  int unsigned gap_max = 4;

  // N of the RUN for one simulated cycle of the design, when the item leaves it to the controller
  int unsigned run_n_min = 1;
  int unsigned run_n_max = 1;

  // % of simulated cycles in which the controller sends LOAD_FF_BASE for every tile directly
  // before the RUN, and in which it reads a scratch row directly before the RUN
  int unsigned p_ff_base_before_run = 0;
  int unsigned p_reads_before_run   = 0;

  // the perf window: system_perf counts starts and dones only while it is on
  bit perf_on = 1'b0;

  // every tile's error inside system_cluster, for the tile-error monitor (set by tb_system_top)
  virtual system_probe_if pvif;

  function new(string name = "system_cfg");
    super.new(name);
  endfunction
endclass
