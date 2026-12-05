// Neighbouring commands against the real cluster.
class sys_neighbour_test extends system_base_test;
  `uvm_component_utils(sys_neighbour_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 120;
  endfunction
  function system_vseq_base make_vseq();
    system_neighbour_vseq vs = system_neighbour_vseq::type_id::create("vseq");
    return vs;
  endfunction
endclass
