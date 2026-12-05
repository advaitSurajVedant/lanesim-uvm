// Each command a few times: the environment works.
class hostlink_smoke_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_smoke_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_smoke_vseq vs = hostlink_smoke_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
