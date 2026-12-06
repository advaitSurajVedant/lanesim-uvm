class rows_error_test extends rows_base_test;
  `uvm_component_utils(rows_error_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function rows_vseq_base make_vseq();
    rows_error_vseq vs = rows_error_vseq::type_id::create("error");
    return vs;
  endfunction
endclass
