// Reference agent: sequencer, driver and monitor on the reference copies (lanesim_ref_if).
class lanesim_ref_agent extends uvm_agent;
  `uvm_component_utils(lanesim_ref_agent)
  uvm_sequencer #(lanesim_ref_item) sqr;
  lanesim_ref_driver                drv;
  lanesim_ref_monitor               mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    sqr = uvm_sequencer #(lanesim_ref_item)::type_id::create("sqr", this);
    drv = lanesim_ref_driver::type_id::create("drv", this);
    mon = lanesim_ref_monitor::type_id::create("mon", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
