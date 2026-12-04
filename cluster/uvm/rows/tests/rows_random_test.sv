class rows_random_test extends rows_base_test;
  `uvm_component_utils(rows_random_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function rows_vseq_base make_vseq();
    rows_random_vseq vs = rows_random_vseq::type_id::create("random");
    vs.n_sets = progs;
    vs.n_runs = runs;
    return vs;
  endfunction
endclass
