// hostlink_regs_wait_test: result reads that wait.
//   1. a READ, then its result read after 0 to 24 host clocks, so the read waits for the READ in
//      flight for many, a few or no clocks; at 1:1 and 4:1
//   2. a RUN of 1 with runs of 1 to 200 cluster clocks, its result read at once (half of them
//      RSP1 only)
//   3. a RUN of 4 with runs of 100 to 200 clocks, then 30 commands behind it, so pushes wait for
//      the command FIFO too; then every result
class hostlink_regs_wait_vseq extends hostlink_regs_vseq_base;
  `uvm_object_utils(hostlink_regs_wait_vseq)
  function new(string name = "hostlink_regs_wait_vseq");
    super.new(name);
  endfunction
  task body();
    hostlink_regs_cfg c = rcfg();
    real         h0 = c.vif.host_ns, c0 = c.vif.cluster_ns;
    int unsigned r0 = c.run_min, r1 = c.run_max;
    logic [63:0] r;
    real         host_ns [2] = '{10.0, 10.0};
    real         clu_ns  [2] = '{10.0, 40.0};
    unread_max = 24;
    foreach (host_ns[i]) begin
      set_clocks(host_ns[i], clu_ns[i]);
      // 1. a READ in flight
      c.run_min = 1; c.run_max = 10;
      for (int k = 0; k <= 24; k++) begin
        send(rand_cmd_of(CMD_WRITE));
        send(rand_cmd_of(CMD_READ));
        host_clocks(k);
        read_result(r);
      end
      // 2. a RUN of 1, short to long
      for (int k = 0; k < 12; k++) begin
        c.run_min = 1 + 18 * k; c.run_max = 1 + 18 * k;
        send(make_run(1));
        read_result(r, k % 2);
      end
      // 3. pushes behind a long RUN
      c.run_min = 100; c.run_max = 200;
      for (int k = 0; k < 3; k++) begin
        send(make_run(4));
        repeat (30) send(rand_cmd_of($urandom_range(1) ? CMD_WRITE : CMD_READ));
        drain();
      end
    end
    c.run_min = r0; c.run_max = r1;
    set_clocks(h0, c0);
  endtask
endclass
