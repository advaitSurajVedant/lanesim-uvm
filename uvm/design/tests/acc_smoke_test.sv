// Is it alive? Every lane counts up by 1 for 40 cycles.
class acc_smoke_test extends acc_base_test;
  `uvm_component_utils(acc_smoke_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 40;
  endfunction
  function lane_stim make_stim(int lane);
    acc_count_stim s = new();
    return s;
  endfunction
endclass
