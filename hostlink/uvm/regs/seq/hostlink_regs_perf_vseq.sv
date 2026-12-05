// hostlink_regs_perf_test: the measurements of the register front-end level (uvm/README.md), at
// the clocks given by plusargs, once with the bus back to back (gap 0) and once at the CPU's pace
// (bus_valid low 4 clocks between transfers: 5 clocks per access).
//   1. WRITE: 100 WRITEs, each with new data: 3 stores each
//   2. READ, one at a time: push it, read its result (RSP0, RSP1), 50 times
//   3. READ, a stream: 100 READs with up to 8 results unread, then the rest
//   4. RUN of 1 with the same N, one at a time, runs of 1 cluster clock: 1 store, 2 loads, 50 times
//   5. the example design's host work: per simulated cycle 6 WRITEs, a RUN of 1, 8 READs, then
//      the 9 results; 100 cycles, runs of 48 clocks
// Host clocks are counted from the first transfer to the end of the last one.
class hostlink_regs_perf_vseq extends hostlink_regs_vseq_base;
  `uvm_object_utils(hostlink_regs_perf_vseq)
  int unsigned n = 100, n_one = 50, n_in = 6, n_out = 8, run_clocks = 48;
  function new(string name = "hostlink_regs_perf_vseq");
    super.new(name);
  endfunction

  function real clocks_since(realtime t0, int unsigned count);
    return ($realtime - t0) / p_sequencer.cfg.vif.host_ns / real'(count);
  endfunction

  task body();
    hostlink_regs_cfg      c = rcfg();
    hostlink_cluster_model m = p_sequencer.sb.model;
    int unsigned           pace [2] = '{0, 4};
    string                 name [2] = '{"back to back", "5 clocks per access"};
    logic [63:0]           r;
    realtime               t0;
    int unsigned           s0;
    real                   w, r1, rs, run, host, cluster;
    c.p_stall = 0;
    foreach (pace[p]) begin
      c.bus_gap_min = pace[p];
      c.bus_gap_max = pace[p];
      c.run_min = 1; c.run_max = 1;
      drain();

      // 1. WRITE
      t0 = $realtime;
      for (int i = 0; i < n; i++) send(make(CMD_WRITE, 0, i % 16, rand_word()));
      w = clocks_since(t0, n);
      drain();

      // 2. READ, one at a time
      t0 = $realtime;
      repeat (n_one) begin
        send(make(CMD_READ, 0, $urandom_range(15), '0));
        read_result(r);
      end
      r1 = clocks_since(t0, n_one);
      drain();

      // 3. READ, a stream
      unread_max = 8;
      t0 = $realtime;
      repeat (n) send(make(CMD_READ, 0, $urandom_range(15), '0));
      while (owed() > 0) read_result(r);
      rs = clocks_since(t0, n);
      drain();

      // 4. RUN of 1, one at a time
      send(make_run(1));
      read_result(r);
      t0 = $realtime;
      repeat (n_one) begin
        send(make_run(1));
        read_result(r);
      end
      run = clocks_since(t0, n_one);
      drain();

      // 5. the example design
      c.run_min = run_clocks; c.run_max = run_clocks;
      unread_max = 24;
      s0 = m.start_clock.size();
      t0 = $realtime;
      for (int k = 0; k < n; k++) begin
        for (int i = 0; i < n_in; i++) send(make(CMD_WRITE, 0, 16 + i, rand_word()));
        send(make_run(1));
        for (int i = 0; i < n_out; i++) send(make(CMD_READ, 0, 32 + i, '0));
        while (owed() > 0) read_result(r);
      end
      host    = clocks_since(t0, n);
      cluster = real'(m.start_clock[m.start_clock.size() - 1] - m.start_clock[s0]) / real'(n - 1);
      drain();

      `uvm_info("PERF", $sformatf({"through hostlink_regs, %s, host %0.2f ns, cluster %0.2f ns:\n",
        "  host clocks per WRITE, a stream of %0d (3 stores)                 %0.2f\n",
        "  host clocks per READ, one at a time (1 store, 2 loads)            %0.2f\n",
        "  host clocks per READ, a stream of %0d, up to 8 unread             %0.2f\n",
        "  host clocks per RUN of 1, one at a time, runs of 1 clock          %0.2f\n",
        "  example design, runs of %0d clocks: host clocks per simulated cycle %0.1f, cluster clocks per simulated cycle %0.1f"},
        name[p], c.vif.host_ns, c.vif.cluster_ns, n, w, r1, n, rs, run, run_clocks, host, cluster), UVM_NONE)
    end
  endtask
endclass
