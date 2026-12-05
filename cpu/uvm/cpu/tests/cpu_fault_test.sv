// Each cause of fault in its own run, each followed by a clean run after reset.
class cpu_fault_test extends cpu_base_test;
  `uvm_component_utils(cpu_fault_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    cpu_fault_vseq vs = cpu_fault_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
