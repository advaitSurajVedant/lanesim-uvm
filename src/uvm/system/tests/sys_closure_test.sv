// Everything in one simulation; fails below 100% coverage. +LONG_RUN=n: the long RUN's N.
class sys_closure_test extends system_base_test;
  `uvm_component_utils(sys_closure_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 0;
    need_full_cov = 1'b1;
  endfunction
  function system_vseq_base make_vseq();
    system_closure_vseq vs = system_closure_vseq::type_id::create("vseq");
    int unsigned        v;
    if ($value$plusargs("LONG_RUN=%d", v)) vs.long_n = v;
    return vs;
  endfunction
endclass
