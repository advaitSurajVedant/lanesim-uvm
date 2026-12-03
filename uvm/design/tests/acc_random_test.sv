// 64 random tests with different seeds.
class acc_random_test extends acc_base_test;
  `uvm_component_utils(acc_random_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 500;
  endfunction
  function lane_stim make_stim(int lane);
    acc_random_stim s = new();
    return s;
  endfunction
endclass
