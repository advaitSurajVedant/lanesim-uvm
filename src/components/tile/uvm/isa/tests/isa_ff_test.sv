class isa_ff_test extends isa_base_test;
  `uvm_component_utils(isa_ff_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function isa_vseq_base make_vseq();
    isa_random_vseq vs = isa_random_vseq::type_id::create("ff");
    vs.n_progs    = progs / 2 + 1;
    vs.n_runs     = 12;
    vs.min_ff_dst = 40;
    return vs;
  endfunction
endclass
