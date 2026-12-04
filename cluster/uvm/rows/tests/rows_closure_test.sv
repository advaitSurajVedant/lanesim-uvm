class rows_closure_test extends rows_base_test;
  `uvm_component_utils(rows_closure_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function rows_vseq_base make_vseq();
    rows_closure_vseq vs = rows_closure_vseq::type_id::create("closure");
    vs.n_sets = progs;
    return vs;
  endfunction
  function void check_phase(uvm_phase phase);
    if (env.cov.total() < 100.0)
      `uvm_error("COVERAGE", "the full set of sequences did not close coverage: see the report")
  endfunction
endclass
