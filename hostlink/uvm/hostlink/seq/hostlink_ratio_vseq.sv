// hostlink_ratio_test: random traffic at each clock ratio, f_host : f_cluster
class hostlink_ratio_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_ratio_vseq)
  function new(string name = "hostlink_ratio_vseq");
    super.new(name);
  endfunction
  task body();
    // host period, cluster period (ns): 1:4, 1:2, 1:1, 2:1, 4:1, then two unrelated pairs
    real host_ns    [7] = '{40.0, 20.0, 10.0, 10.0, 10.0, 10.0, 13.1};
    real cluster_ns [7] = '{10.0, 10.0, 10.0, 20.0, 40.0, 13.7,  7.3};
    real h0 = p_sequencer.cfg.vif.host_ns, c0 = p_sequencer.cfg.vif.cluster_ns;
    foreach (host_ns[i]) begin
      set_clocks(host_ns[i], cluster_ns[i]);
      traffic(n_cmds / 7 + 1);
    end
    set_clocks(h0, c0);
  endtask
endclass
