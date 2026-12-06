// Everything in one simulation; fails below 100% coverage.
class sys_closure_test extends system_base_test;
  `uvm_component_utils(sys_closure_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 0;
    need_full_cov = 1'b1;
  endfunction
  function system_vseq_base make_vseq();
    system_closure_vseq vs = system_closure_vseq::type_id::create("vseq");
    return vs;
  endfunction
endclass
