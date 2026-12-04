class rows_xchg_test extends rows_base_test;
  `uvm_component_utils(rows_xchg_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function rows_vseq_base make_vseq();
    rows_xchg_vseq vs = rows_xchg_vseq::type_id::create("xchg");
    return vs;
  endfunction
endclass
