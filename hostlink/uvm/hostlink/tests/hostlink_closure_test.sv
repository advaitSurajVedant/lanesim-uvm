// Every sequence in one simulation: must reach 100% of every covergroup.
class hostlink_closure_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_closure_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_knobs();
    cfg.p_stall = 10; cfg.stall_min = 1; cfg.stall_max = 24;
    cfg.run_min = 1;  cfg.run_max = 30;
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_closure_vseq vs = hostlink_closure_vseq::type_id::create("vs");
    return vs;
  endfunction
  function void check_phase(uvm_phase phase);
    if (env.cov.total() < 100.0)
      `uvm_error("COVERAGE", "the full set of sequences did not close coverage: see the report")
  endfunction
endclass
