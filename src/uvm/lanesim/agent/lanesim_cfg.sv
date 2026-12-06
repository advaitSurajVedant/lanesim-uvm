// The environment's knobs, the interfaces and the backdoor objects. tb_lanesim_top sets the
// interfaces and objects; a test sets the knobs from plusargs.
class lanesim_cfg extends uvm_object;
  `uvm_object_utils(lanesim_cfg)
  virtual lanesim_if       vif;
  virtual lanesim_probe_if pvif;
  virtual lanesim_ref_if   ref_vif[$];   // the reference copies, REF_COPIES of them
  lanesim_tile_probe       tile_probe[$];
  lanesim_cluster_probe    cluster_probe;

  int unsigned tiles      = 2;           // TILES of the lanesim under test (tb_lanesim_top)
  string       dname      = "acc2";       // the build's design: its image is <img_dir>/<design>/image.hex
  string       img_dir    = "build";     // the images: <img_dir>/acc2/image.hex and so on
  int unsigned max_clocks = 400_000;     // host clocks from the release of rst_n to the end, at most
  int unsigned settle     = 3;           // cluster clocks after start or done before the rows are read
  int unsigned max_msgs   = 10;          // mismatch messages printed per check

  // the stream: in_valid low gap_min to gap_max clocks before a word, or 0 clocks (back to back)
  // with chance 100 - p_gap %
  int unsigned gap_min    = 0;
  int unsigned gap_max    = 0;
  int unsigned p_gap      = 0;

  // the image now in the stream, for the coverage; set by the sequence before each stream
  lanesim_image img;

  function new(string name = "lanesim_cfg");
    super.new(name);
  endfunction
endclass
