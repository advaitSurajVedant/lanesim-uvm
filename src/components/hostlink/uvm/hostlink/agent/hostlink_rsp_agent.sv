// Result agent: driver (rsp_ready) and monitor on the host's result port. Passive: the monitor
// only, as for the command agent.
class hostlink_rsp_agent extends uvm_agent;
  `uvm_component_utils(hostlink_rsp_agent)
  hostlink_rsp_driver  drv;
  hostlink_rsp_monitor mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (get_is_active() == UVM_ACTIVE) drv = hostlink_rsp_driver::type_id::create("drv", this);
    mon = hostlink_rsp_monitor::type_id::create("mon", this);
  endfunction
endclass
