// What one side (tile or reference) showed in one simulated cycle, for every lane.
class cycle_result extends uvm_object;
  `uvm_object_utils(cycle_result)
  int unsigned cycle;
  in_vec_t     in_vec  [LANES];
  out_vec_t    out_vec [LANES];
  out_vec_t    known   [LANES];  // 0 where the reference value was X (4-state simulators)

  function new(string name = "cycle_result");
    super.new(name);
  endfunction
endclass
