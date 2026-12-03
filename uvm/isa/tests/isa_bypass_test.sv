class isa_bypass_test extends isa_base_test;
  `uvm_component_utils(isa_bypass_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function isa_vseq_base make_vseq();
    return isa_bypass_vseq::type_id::create("bypass");
  endfunction
endclass
