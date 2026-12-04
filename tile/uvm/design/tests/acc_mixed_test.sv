// The batch: 8 different lane tests x 8 lanes each, all in one run.
class acc_mixed_test extends acc_base_test;
  `uvm_component_utils(acc_mixed_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 300;
  endfunction
  function lane_stim make_stim(int lane);
    return stim_by_index(lane / 8);
  endfunction
endclass
