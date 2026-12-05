// R6: resets with the bus idle, during a waiting push and during a waiting read.
class hostlink_regs_reset_test extends hostlink_regs_base_test;
  `uvm_component_utils(hostlink_regs_reset_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_knobs();
    cfg.run_min = 1; cfg.run_max = 10;
    rcfg.bus_gap_min = 0; rcfg.bus_gap_max = 2;
  endfunction
  function hostlink_regs_vseq_base make_regs_vseq();
    hostlink_regs_reset_vseq vs = hostlink_regs_reset_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
