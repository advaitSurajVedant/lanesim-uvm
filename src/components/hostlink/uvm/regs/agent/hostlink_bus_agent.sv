// Bus agent: plays the CPU on hostlink_regs' bus. Sequencer, driver and monitor.
typedef uvm_sequencer #(hostlink_bus_item) hostlink_bus_sequencer;

class hostlink_bus_agent extends uvm_agent;
  `uvm_component_utils(hostlink_bus_agent)
  hostlink_bus_sequencer sqr;
  hostlink_bus_driver    drv;
  hostlink_bus_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    sqr = hostlink_bus_sequencer::type_id::create("sqr", this);
    drv = hostlink_bus_driver::type_id::create("drv", this);
    mon = hostlink_bus_monitor::type_id::create("mon", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
