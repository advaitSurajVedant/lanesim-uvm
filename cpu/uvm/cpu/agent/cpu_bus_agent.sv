// Bus agent: the responder on the external bus and the monitor of the bus and the status pins.
class cpu_bus_agent extends uvm_agent;
  `uvm_component_utils(cpu_bus_agent)
  cpu_bus_responder resp;
  cpu_pin_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    resp = cpu_bus_responder::type_id::create("resp", this);
    mon  = cpu_pin_monitor::type_id::create("mon", this);
  endfunction
endclass
