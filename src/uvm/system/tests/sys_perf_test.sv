// Measurements: clocks per simulated cycle, one RUN of 1 per cycle and one RUN of 100.
class sys_perf_test extends system_base_test;
  `uvm_component_utils(sys_perf_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 0;
  endfunction
  function system_vseq_base make_vseq();
    system_perf_vseq vs = system_perf_vseq::type_id::create("vseq");
    return vs;
  endfunction
endclass
