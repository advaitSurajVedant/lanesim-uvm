// Sends one command to the command sequencer.
class hostlink_cmd_seq extends uvm_sequence #(hostlink_cmd_item);
  `uvm_object_utils(hostlink_cmd_seq)
  hostlink_cmd_item it;
  function new(string name = "hostlink_cmd_seq");
    super.new(name);
  endfunction
  task body();
    hostlink_cmd_item req = hostlink_cmd_item::type_id::create("req");
    req.copy(it);
    start_item(req);
    finish_item(req);
  endtask
endclass
