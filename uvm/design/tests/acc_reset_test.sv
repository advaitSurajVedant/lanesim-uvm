// Resets and holds: frequent resets (with en = 0 and 1) mixed with long holds.
class acc_reset_test extends acc_base_test;
  `uvm_component_utils(acc_reset_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 300;
  endfunction
  function lane_stim make_stim(int lane);
    return stim_by_index(lane % 2 == 0 ? 3 : 2);   // reset, hold, reset, hold, ...
  endfunction
endclass
