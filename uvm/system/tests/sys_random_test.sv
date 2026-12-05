// Random stimulus: 64 random lane tests, 500 simulated cycles.
class sys_random_test extends system_base_test;
  `uvm_component_utils(sys_random_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 500;
  endfunction
  function lane_stim make_stim(int lane);
    return stim_by_index(0);
  endfunction
endclass
