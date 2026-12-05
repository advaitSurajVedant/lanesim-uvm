// RUN with a count: N = 1 to 20 per simulated cycle, inputs held.
class sys_run_test extends system_base_test;
  `uvm_component_utils(sys_run_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 200;
  endfunction
  function system_vseq_base make_vseq();
    system_run_vseq vs = system_run_vseq::type_id::create("vseq");
    return vs;
  endfunction
endclass
