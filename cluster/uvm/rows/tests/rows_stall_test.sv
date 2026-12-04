class rows_stall_test extends rows_base_test;
  `uvm_component_utils(rows_stall_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function rows_vseq_base make_vseq();
    rows_stall_vseq vs = rows_stall_vseq::type_id::create("stall");
    return vs;
  endfunction
endclass
