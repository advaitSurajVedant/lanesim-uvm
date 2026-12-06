// Measurements: host clocks per command through the registers, and per simulated cycle of the
// example design (uvm/README.md, Register front-end level). Not in make regress.
class hostlink_regs_perf_test extends hostlink_regs_base_test;
  `uvm_component_utils(hostlink_regs_perf_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_regs_vseq_base make_regs_vseq();
    hostlink_regs_perf_vseq vs = hostlink_regs_perf_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
