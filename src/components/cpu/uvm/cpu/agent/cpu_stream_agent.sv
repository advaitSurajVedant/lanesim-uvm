// Stream agent: sequencer, driver and monitor on the input stream. Passive (is_active =
// UVM_PASSIVE, set before this agent is built): the monitor only, for a testbench in which
// something else drives the stream. ap carries the monitor's reports.
class cpu_stream_agent extends uvm_agent;
  `uvm_component_utils(cpu_stream_agent)
  cpu_stream_sequencer sqr;
  cpu_stream_driver    drv;
  cpu_stream_monitor   mon;
  uvm_analysis_port #(cpu_obs) ap;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (get_is_active() == UVM_ACTIVE) begin
      sqr = cpu_stream_sequencer::type_id::create("sqr", this);
      drv = cpu_stream_driver::type_id::create("drv", this);
    end
    mon = cpu_stream_monitor::type_id::create("mon", this);
    ap  = new("ap", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    if (get_is_active() == UVM_ACTIVE) drv.seq_item_port.connect(sqr.seq_item_export);
    mon.ap.connect(ap);
  endfunction
endclass
