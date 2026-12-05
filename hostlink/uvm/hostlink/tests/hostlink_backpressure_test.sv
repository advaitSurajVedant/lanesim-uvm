// H3: the host stops taking results; the cluster runs long; both FIFOs fill.
class hostlink_backpressure_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_backpressure_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_backpressure_vseq vs = hostlink_backpressure_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
