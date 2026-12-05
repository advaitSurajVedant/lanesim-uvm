// Cluster agent: the cluster model (it drives the cluster's outputs) and a monitor of the ports.
class hostlink_cluster_agent extends uvm_agent;
  `uvm_component_utils(hostlink_cluster_agent)
  hostlink_cluster_model   model;
  hostlink_cluster_monitor mon;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    model = hostlink_cluster_model::type_id::create("model", this);
    mon   = hostlink_cluster_monitor::type_id::create("mon", this);
  endfunction
endclass
