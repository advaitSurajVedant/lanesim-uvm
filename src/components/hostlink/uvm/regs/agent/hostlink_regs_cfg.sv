// The knobs of the register front-end level, on top of the link level's. The bus agent reads the
// bus interface from here.
class hostlink_regs_cfg extends hostlink_cfg;
  `uvm_object_utils(hostlink_regs_cfg)
  virtual hostlink_regs_if bvif;

  // host clocks with bus_valid low before each transfer: 0 = back to back, 4 = the CPU's pace of
  // 5 clocks per access
  int unsigned bus_gap_min = 0;
  int unsigned bus_gap_max = 4;
  // results a program leaves unread before it reads one, at most RB_DEPTH + DEPTH = 24
  int unsigned unread = 8;
  // falls of rst_n seen so far (the bus driver counts them); a sequence compares it to know
  // whether a result it is owed was flushed
  int unsigned resets = 0;

  function new(string name = "hostlink_regs_cfg");
    super.new(name);
  endfunction
endclass
