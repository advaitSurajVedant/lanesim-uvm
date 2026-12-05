// A program checks the core's own results: a smoke test of the core as configured, not ISA verification.
class cpu_selfcheck_test extends cpu_base_test;
  `uvm_component_utils(cpu_selfcheck_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    cpu_selfcheck_vseq vs = cpu_selfcheck_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
