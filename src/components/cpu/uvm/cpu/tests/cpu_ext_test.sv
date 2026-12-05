// External transfers with 0 waits, 1 wait and random waits up to 20 clocks, back to back, and code on the bus.
class cpu_ext_test extends cpu_base_test;
  `uvm_component_utils(cpu_ext_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    cpu_ext_vseq vs = cpu_ext_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
