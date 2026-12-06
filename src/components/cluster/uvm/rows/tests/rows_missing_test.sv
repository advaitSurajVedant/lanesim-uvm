class rows_missing_test extends rows_base_test;
  `uvm_component_utils(rows_missing_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function rows_vseq_base make_vseq();
    return rows_missing_vseq::type_id::create("missing");
  endfunction
endclass
