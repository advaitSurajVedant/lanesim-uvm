// Virtual sequencer of the register front-end level: the link level's, plus the bus sequencer.
class hostlink_regs_vsqr extends hostlink_vsqr;
  `uvm_component_utils(hostlink_regs_vsqr)
  hostlink_bus_sequencer bus_sqr;
  hostlink_regs_cfg      rcfg;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass
