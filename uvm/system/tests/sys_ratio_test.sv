// Clock ratios f_host : f_cluster of 1:1, 1:3, 3:1 and 10 ns : 13.7 ns, 60 cycles each.
class sys_ratio_test extends system_base_test;
  `uvm_component_utils(sys_ratio_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 240;
  endfunction
  function system_vseq_base make_vseq();
    system_ratio_vseq vs = system_ratio_vseq::type_id::create("vseq");
    return vs;
  endfunction
endclass
