// H10: RUN with a count: N = 0 to 200, the early stop on error, the barrier behind READs.
class hostlink_run_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_run_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_run_vseq vs = hostlink_run_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
