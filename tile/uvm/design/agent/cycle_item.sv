// Transactions
// One simulated clock cycle of inputs, for every lane.
class cycle_item extends uvm_sequence_item;
  `uvm_object_utils(cycle_item)
  int unsigned cycle;
  in_vec_t     in_vec [LANES];

  function new(string name = "cycle_item");
    super.new(name);
  endfunction
endclass
