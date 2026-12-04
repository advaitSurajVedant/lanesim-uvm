class rows_host_test extends rows_base_test;
  `uvm_component_utils(rows_host_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function rows_vseq_base make_vseq();
    rows_host_vseq vs = rows_host_vseq::type_id::create("host");
    return vs;
  endfunction
endclass
