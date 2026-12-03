// Sequence: ask every lane's stimulus for its next inputs, once per simulated cycle
class batch_seq extends uvm_sequence #(cycle_item);
  `uvm_object_utils(batch_seq)
  lane_stim    stims [LANES];
  int unsigned n_cycles = 100;

  function new(string name = "batch_seq");
    super.new(name);
  endfunction

  task body();
    for (int unsigned c = 0; c < n_cycles; c++) begin
      cycle_item it = cycle_item::type_id::create($sformatf("cycle_%0d", c));
      start_item(it);
      it.cycle = c;
      for (int i = 0; i < LANES; i++) it.in_vec[i] = stims[i].next(c);
      finish_item(it);
    end
  endtask
endclass
