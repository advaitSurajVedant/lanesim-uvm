// Measurements: READ latency and clocks per simulated cycle (uvm/README.md).
class hostlink_perf_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_perf_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_perf_vseq vs = hostlink_perf_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
