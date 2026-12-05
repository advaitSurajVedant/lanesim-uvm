// R1, R2: each command by hand through the registers, each result read back.
class hostlink_regs_smoke_test extends hostlink_regs_base_test;
  `uvm_component_utils(hostlink_regs_smoke_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_regs_vseq_base make_regs_vseq();
    hostlink_regs_smoke_vseq vs = hostlink_regs_smoke_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
