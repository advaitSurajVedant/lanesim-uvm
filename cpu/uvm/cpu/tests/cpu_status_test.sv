// The status and value registers: every status pattern, value by word, half and byte.
class cpu_status_test extends cpu_base_test;
  `uvm_component_utils(cpu_status_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    cpu_status_vseq vs = cpu_status_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
