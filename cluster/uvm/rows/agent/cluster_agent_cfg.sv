// Agent: driver, monitor and sequencer on the cluster's ports
class cluster_agent_cfg extends uvm_object;
  `uvm_object_utils(cluster_agent_cfg)
  virtual cluster_if vif;
  function new(string name = "cluster_agent_cfg");
    super.new(name);
  endfunction
endclass
