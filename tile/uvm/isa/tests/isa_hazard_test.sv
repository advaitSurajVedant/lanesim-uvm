class isa_hazard_test extends isa_base_test;
  `uvm_component_utils(isa_hazard_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function isa_vseq_base make_vseq();
    isa_random_vseq vs = isa_random_vseq::type_id::create("hazard");
    vs.n_progs    = progs;
    vs.n_runs     = runs;
    vs.min_hazard = 70;
    vs.max_nop    = 5;
    return vs;
  endfunction
endclass
