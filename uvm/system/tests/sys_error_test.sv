// The error path: READ of a missing tile, RUN with error, RUN of 5 stops after 1, reset.
class sys_error_test extends system_base_test;
  `uvm_component_utils(sys_error_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 80;
  endfunction
  function system_vseq_base make_vseq();
    system_error_vseq vs = system_error_vseq::type_id::create("vseq");
    return vs;
  endfunction
endclass
