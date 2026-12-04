// Sequences
// Sends one cluster_item to the agent's sequencer.
class item_seq extends uvm_sequence #(cluster_item);
  `uvm_object_utils(item_seq)
  cluster_item it;
  function new(string name = "item_seq");
    super.new(name);
  endfunction
  task body();
    cluster_item req = cluster_item::type_id::create("req");
    req.copy(it);
    start_item(req);
    finish_item(req);
  endtask
endclass
