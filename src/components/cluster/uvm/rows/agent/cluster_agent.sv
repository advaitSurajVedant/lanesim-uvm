class cluster_agent extends uvm_agent;
  `uvm_component_utils(cluster_agent)
  cluster_sequencer sqr;
  cluster_driver    drv;
  cluster_monitor   mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    sqr = cluster_sequencer::type_id::create("sqr", this);
    drv = cluster_driver::type_id::create("drv", this);
    mon = cluster_monitor::type_id::create("mon", this);
  endfunction

  function void connect_phase(uvm_phase phase);
    drv.seq_item_port.connect(sqr.seq_item_export);
  endfunction
endclass
