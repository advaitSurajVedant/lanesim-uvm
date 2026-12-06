// Stream agent: the driver that plays the source of the input stream, and its monitor.
class cpu_stream_agent extends uvm_agent;
  `uvm_component_utils(cpu_stream_agent)
  cpu_stream_driver  drv;
  cpu_stream_monitor mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    drv = cpu_stream_driver::type_id::create("drv", this);
    mon = cpu_stream_monitor::type_id::create("mon", this);
  endfunction
endclass
