// A slow host: long stalls on results, gaps between commands.
class sys_slow_host_test extends system_base_test;
  `uvm_component_utils(sys_slow_host_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 200;
  endfunction
  function system_vseq_base make_vseq();
    system_slow_host_vseq vs = system_slow_host_vseq::type_id::create("vseq");
    return vs;
  endfunction
endclass
