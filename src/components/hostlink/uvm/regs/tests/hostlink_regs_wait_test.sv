// R4: result reads that wait for a READ in flight and for RUNs of up to 200 clocks; pushes that
// wait behind a long RUN.
class hostlink_regs_wait_test extends hostlink_regs_base_test;
  `uvm_component_utils(hostlink_regs_wait_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_knobs();
    rcfg.bus_gap_min = 0; rcfg.bus_gap_max = 2;
  endfunction
  function hostlink_regs_vseq_base make_regs_vseq();
    hostlink_regs_wait_vseq vs = hostlink_regs_wait_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
