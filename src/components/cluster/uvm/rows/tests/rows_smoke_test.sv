class rows_smoke_test extends rows_base_test;
  `uvm_component_utils(rows_smoke_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function rows_vseq_base make_vseq();
    rows_smoke_vseq vs = rows_smoke_vseq::type_id::create("smoke");
    return vs;
  endfunction
endclass
