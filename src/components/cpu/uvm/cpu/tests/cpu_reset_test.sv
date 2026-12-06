// Reset while idle, during a RAM access and during a waiting external transfer; a clean run after each.
class cpu_reset_test extends cpu_base_test;
  `uvm_component_utils(cpu_reset_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    cpu_reset_vseq vs = cpu_reset_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
