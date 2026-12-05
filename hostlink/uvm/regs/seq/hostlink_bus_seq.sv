// Sends one job to the bus sequencer and keeps the answered item.
class hostlink_bus_seq extends uvm_sequence #(hostlink_bus_item);
  `uvm_object_utils(hostlink_bus_seq)
  hostlink_bus_item it;      // the job; after body, the answered item
  function new(string name = "hostlink_bus_seq");
    super.new(name);
  endfunction
  task body();
    hostlink_bus_item req = hostlink_bus_item::type_id::create("req");
    req.copy(it);
    start_item(req);
    finish_item(req);
    it = req;
  endtask
endclass
