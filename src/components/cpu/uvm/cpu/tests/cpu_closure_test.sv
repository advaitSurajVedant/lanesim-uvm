// Every sequence in one simulation: must reach 100% of every covergroup.
class cpu_closure_test extends cpu_base_test;
  `uvm_component_utils(cpu_closure_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function cpu_vseq_base make_vseq();
    cpu_closure_vseq vs = cpu_closure_vseq::type_id::create("vs");
    return vs;
  endfunction
  function void check_phase(uvm_phase phase);
    if (env.cov.total() < 100.0)
      `uvm_error("COVERAGE", "the full set of sequences did not close coverage: see the report")
  endfunction
endclass
