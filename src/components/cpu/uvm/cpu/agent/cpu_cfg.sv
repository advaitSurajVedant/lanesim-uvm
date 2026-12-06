// The environment's knobs and the interface, shared by every component. A test sets the knobs
// from plusargs; a sequence may change them between runs.
class cpu_cfg extends uvm_object;
  `uvm_object_utils(cpu_cfg)
  virtual cpu_if vif;

  // bus responder: each transfer waits wait_min to wait_max clocks before bus_ready, or 0 clocks
  // with chance (100 - p_wait) %
  int unsigned wait_min   = 0;
  int unsigned wait_max   = 0;
  int unsigned p_wait     = 100;

  // stream (cpu_stream_seq): in_valid stays low gap_min to gap_max clocks before each word, or 0 clocks
  // (back to back) with chance (100 - p_gap) %
  int unsigned gap_min    = 0;
  int unsigned gap_max    = 0;
  int unsigned p_gap      = 100;
  // set by a sequence, in reset only: drop the stream's words not yet taken (cpu_stream_driver)
  bit          stream_flush = 1'b0;

  // programs: <prog_dir>/<name>.hex, built by the Makefile
  string       prog_dir   = "build/prog";
  // a run that has not ended after this many clocks is stuck
  int unsigned max_clocks = 2_000_000;

  // the scoreboard prints the clocks between changes of value (cpu_perf_test)
  bit          perf       = 1'b0;

  function new(string name = "cpu_cfg");
    super.new(name);
  endfunction
endclass
