// The lane stimulus at four clock ratios f_host : f_cluster, a quarter of the cycles each:
// 1:1 (10 ns : 10 ns), 1:3 (30 ns : 10 ns), 3:1 (10 ns : 30 ns), 10 ns : 13.7 ns. The link is
// drained before each change of the periods.
class system_ratio_vseq extends system_vseq_base;
  `uvm_object_utils(system_ratio_vseq)
  real host_ns    [4] = '{10.0, 30.0, 10.0, 10.0};
  real cluster_ns [4] = '{10.0, 10.0, 30.0, 13.7};

  function new(string name = "system_ratio_vseq");
    super.new(name);
  endfunction

  task body();
    foreach (host_ns[k]) begin
      set_clocks(host_ns[k], cluster_ns[k]);
      chunk(n_cycles / 4);
    end
    set_clocks(10.0, 10.0);
  endtask
endclass
