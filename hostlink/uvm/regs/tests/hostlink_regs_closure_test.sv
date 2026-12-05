// R8: every sequence of this level in one simulation; must reach 100% of its 6 covergroups.
class hostlink_regs_closure_test extends hostlink_regs_base_test;
  `uvm_component_utils(hostlink_regs_closure_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_regs_vseq_base make_regs_vseq();
    hostlink_regs_closure_vseq vs = hostlink_regs_closure_vseq::type_id::create("vs");
    return vs;
  endfunction
  function void check_phase(uvm_phase phase);
    if (rcov().regs_total() < 100.0)
      `uvm_error("COVERAGE", "the full set of sequences did not close coverage: see the report")
  endfunction
endclass
