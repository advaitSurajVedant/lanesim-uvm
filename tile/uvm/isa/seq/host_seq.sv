// Sequences
// Sends one host_item to a tile's sequencer.
class host_seq extends uvm_sequence #(host_item);
  `uvm_object_utils(host_seq)
  host_item it;
  function new(string name = "host_seq");
    super.new(name);
  endfunction
  task body();
    host_item req = host_item::type_id::create("req");
    req.copy(it);
    start_item(req);
    finish_item(req);
  endtask
endclass
