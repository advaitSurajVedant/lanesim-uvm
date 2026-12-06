// A short program sets value and ends in pass: the environment works.
class cpu_smoke_test extends cpu_base_test;
  `uvm_component_utils(cpu_smoke_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    cpu_smoke_vseq vs = cpu_smoke_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
