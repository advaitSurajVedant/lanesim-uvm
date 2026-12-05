class rows_length_test extends rows_base_test;
  `uvm_component_utils(rows_length_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function rows_vseq_base make_vseq();
    rows_length_vseq vs = rows_length_vseq::type_id::create("length");
    return vs;
  endfunction
endclass
