// C8: 65,540 runs back to back, so cycles passes 2^16. +RUNS=n for another count.
class rows_count_test extends rows_base_test;
  `uvm_component_utils(rows_count_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function rows_vseq_base make_vseq();
    rows_count_vseq vs = rows_count_vseq::type_id::create("count");
    int unsigned v;
    if ($value$plusargs("RUNS=%d", v)) vs.n_runs = v;
    return vs;
  endfunction
endclass
