// Random tests
class isa_random_test extends isa_base_test;
  `uvm_component_utils(isa_random_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function isa_vseq_base make_vseq();
    isa_random_vseq vs = isa_random_vseq::type_id::create("random");
    vs.n_progs = progs;
    vs.n_runs  = runs;
    return vs;
  endfunction
endclass
