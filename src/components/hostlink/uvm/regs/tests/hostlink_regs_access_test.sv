// R7: other offsets, partial byte enables, writes to read-only registers and reads of CMD3 and SIZES,
// between commands.
class hostlink_regs_access_test extends hostlink_regs_base_test;
  `uvm_component_utils(hostlink_regs_access_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_regs_vseq_base make_regs_vseq();
    hostlink_regs_access_vseq vs = hostlink_regs_access_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
