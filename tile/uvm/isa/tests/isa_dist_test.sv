class isa_dist_test extends isa_base_test;
  `uvm_component_utils(isa_dist_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function isa_vseq_base make_vseq();
    isa_dist_vseq vs = isa_dist_vseq::type_id::create("dist");
    vs.n_progs = progs;
    return vs;
  endfunction
endclass
