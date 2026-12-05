// H9: READ bursts of 1 to 40, one READ per cluster clock; then with host stalls.
class hostlink_burst_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_burst_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_burst_vseq vs = hostlink_burst_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
