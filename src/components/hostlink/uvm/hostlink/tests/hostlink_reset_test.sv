// H5: reset while both FIFOs hold words, then traffic that must come through exact.
class hostlink_reset_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_reset_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_reset_vseq vs = hostlink_reset_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
