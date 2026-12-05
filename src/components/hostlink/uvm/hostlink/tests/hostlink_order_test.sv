// H7: RUN and READ mixed, with a slow host: results in the order of their commands.
class hostlink_order_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_order_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_order_vseq vs = hostlink_order_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
