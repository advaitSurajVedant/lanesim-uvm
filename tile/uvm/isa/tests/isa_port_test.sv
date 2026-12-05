class isa_port_test extends isa_base_test;
  `uvm_component_utils(isa_port_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function isa_vseq_base make_vseq();
    return isa_port_vseq::type_id::create("port");
  endfunction
endclass
