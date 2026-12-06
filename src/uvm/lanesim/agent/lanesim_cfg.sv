// The environment's knobs and the interface. A test sets the knobs from plusargs.
class lanesim_cfg extends uvm_object;
  `uvm_object_utils(lanesim_cfg)
  virtual lanesim_if vif;

  int unsigned tiles      = 2;           // TILES of the lanesim under test (tb_lanesim_top)
  string       img_dir    = "build";     // the images: <img_dir>/acc2/image.hex and so on
  int unsigned max_clocks = 400_000;     // host clocks from the release of rst_n to the end, at most

  // the stream: in_valid low gap_min to gap_max clocks before a word, or 0 clocks (back to back)
  // with chance 100 - p_gap %
  int unsigned gap_min    = 0;
  int unsigned gap_max    = 0;
  int unsigned p_gap      = 0;

  bit          counters   = 1'b0;        // lanesim_counters prints its table (ls_run_test)

  // the image now in the stream, for lanesim_counters; set by the sequence before each stream
  lanesim_image img;

  function new(string name = "lanesim_cfg");
    super.new(name);
  endfunction
endclass
