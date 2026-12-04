class isa_short_test extends isa_base_test;
  `uvm_component_utils(isa_short_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function isa_vseq_base make_vseq();
    return isa_short_vseq::type_id::create("short");
  endfunction
endclass
