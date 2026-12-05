// Command agent: sequencer, driver and monitor on the host's command port. Passive (is_active =
// UVM_PASSIVE, set by the env before this agent is built): the monitor only, for a testbench in
// which something else drives the port (the register front-end level).
class hostlink_cmd_agent extends uvm_agent;
  `uvm_component_utils(hostlink_cmd_agent)
  hostlink_cmd_sequencer sqr;
  hostlink_cmd_driver    drv;
  hostlink_cmd_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (get_is_active() == UVM_ACTIVE) begin
      sqr = hostlink_cmd_sequencer::type_id::create("sqr", this);
      drv = hostlink_cmd_driver::type_id::create("drv", this);
    end
    mon = hostlink_cmd_monitor::type_id::create("mon", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    if (get_is_active() == UVM_ACTIVE) drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
