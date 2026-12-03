class isa_error_test extends isa_base_test;
  `uvm_component_utils(isa_error_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function isa_vseq_base make_vseq();
    return isa_error_vseq::type_id::create("error");
  endfunction
endclass
