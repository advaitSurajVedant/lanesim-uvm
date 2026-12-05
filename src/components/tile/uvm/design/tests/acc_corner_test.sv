// Edge cases: overflow, in = 15, walking ones, never enabled.
class acc_corner_test extends acc_base_test;
  `uvm_component_utils(acc_corner_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 200;
  endfunction
  function lane_stim make_stim(int lane);
    case (lane % 4)
      0: return stim_by_index(1);   // overflow
      1: return stim_by_index(6);   // max
      2: return stim_by_index(5);   // walk
      default: return stim_by_index(7);   // idle
    endcase
  endfunction
endclass
