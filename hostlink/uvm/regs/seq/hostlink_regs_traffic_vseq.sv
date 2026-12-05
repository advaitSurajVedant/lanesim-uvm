// hostlink_regs_traffic_test: random commands through the bus at 4 clock ratios, f_host :
// f_cluster = 1:4, 1:1, 4:1 and 10 ns : 13.7 ns. The cluster is slow (the test sets runs of 20 to
// 200 clocks), so the command FIFO fills and pushes wait. At each ratio, three phases: back to
// back with 24 results left unread, the CPU's pace (bus_valid low 4 clocks between transfers)
// with 8, and random gaps of 0 to 4 with 1.
class hostlink_regs_traffic_vseq extends hostlink_regs_vseq_base;
  `uvm_object_utils(hostlink_regs_traffic_vseq)
  function new(string name = "hostlink_regs_traffic_vseq");
    super.new(name);
  endfunction
  task body();
    real         host_ns    [4] = '{40.0, 10.0, 10.0, 10.0};
    real         cluster_ns [4] = '{10.0, 10.0, 40.0, 13.7};
    int unsigned gap_lo [3] = '{0, 4, 0};
    int unsigned gap_hi [3] = '{0, 4, 4};
    int unsigned keep   [3] = '{24, 8, 1};
    hostlink_regs_cfg c = rcfg();
    real h0 = c.vif.host_ns, c0 = c.vif.cluster_ns;
    int unsigned g0 = c.bus_gap_min, g1 = c.bus_gap_max, u0 = unread_max;
    foreach (host_ns[i]) begin
      set_clocks(host_ns[i], cluster_ns[i]);
      foreach (keep[k]) begin
        c.bus_gap_min = gap_lo[k];
        c.bus_gap_max = gap_hi[k];
        unread_max    = keep[k];
        traffic(n_cmds / 12 + 1);
      end
    end
    drain();
    set_clocks(h0, c0);
    c.bus_gap_min = g0; c.bus_gap_max = g1; unread_max = u0;
  endtask
endclass
