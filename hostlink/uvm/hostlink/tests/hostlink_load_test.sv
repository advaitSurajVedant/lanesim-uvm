// H11: LOAD waits for the READs in flight and for the quiet window after a WRITE.
class hostlink_load_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_load_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_load_vseq vs = hostlink_load_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
