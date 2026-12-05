// hostlink_regs_poll_test: a program that never blocks. It reads STATUS and then reads a result
// only if bit 0 is set, or pushes the next command only if bit 1 is set; otherwise it reads STATUS
// again. At 1:4, 1:1, 4:1 and 10 ns : 13.7 ns, with a slow cluster and mostly WRITEs, so the
// command FIFO fills and STATUS takes all 4 values. No transfer may wait: the test fails if one
// does (hostlink_regs_poll_test checks the scoreboard's count).
class hostlink_regs_poll_vseq extends hostlink_regs_vseq_base;
  `uvm_object_utils(hostlink_regs_poll_vseq)
  int unsigned polls = 0;
  function new(string name = "hostlink_regs_poll_vseq");
    super.new(name);
  endfunction

  // n commands, polled
  task polled(int unsigned n);
    logic [1:0]  s;
    logic [63:0] r;
    int unsigned sent = 0, spins = 0;
    while (sent < n || owed() > 0) begin
      status(s);
      polls++;
      if (s[0] && owed() > 0) begin
        read_result(r);
        spins = 0;
      end else if (s[1] && sent < n && owed() < 24) begin
        send(rand_cmd());
        sent++;
        spins = 0;
      end else if (++spins > 100000) begin
        `uvm_error("POLL", $sformatf("STATUS = %b for 100,000 reads in a row; %0d results owed", s, owed()))
        return;
      end
    end
  endtask

  task body();
    real host_ns    [4] = '{40.0, 10.0, 10.0, 10.0};
    real cluster_ns [4] = '{10.0, 10.0, 40.0, 13.7};
    hostlink_regs_cfg c = rcfg();
    real h0 = c.vif.host_ns, c0 = c.vif.cluster_ns;
    w_write = 50; w_run = 10; w_read = 30; w_load = 10;
    unread_max = 24;                            // so send() never reads a result itself
    foreach (host_ns[i]) begin
      set_clocks(host_ns[i], cluster_ns[i]);
      polled(n_cmds / 4 + 1);
    end
    drain();
    set_clocks(h0, c0);
    `uvm_info("POLL", $sformatf("%0d STATUS reads", polls), UVM_LOW)
  endtask
endclass
