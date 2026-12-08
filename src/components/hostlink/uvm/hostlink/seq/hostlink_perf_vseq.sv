// hostlink_perf_test: the measurements of uvm/README.md, at the clocks given by plusargs.
//   1. latency: 50 READs, each sent when the one before has come back; the host never stalls
//   2. the example design's host work: 100 simulated cycles of 6 input rows written, RUN of 1,
//      8 output rows read, commands sent back to back, runs of 48 clocks
//   3. a burst of 100 READs sent back to back: cluster clocks per READ
//   4. one RUN of 100 cycles, runs of 48 clocks: cluster clocks per simulated cycle
class hostlink_perf_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_perf_vseq)
  int unsigned n_cycles = 100, n_in = 6, n_out = 8, run_clocks = 48, n_burst = 100;
  function new(string name = "hostlink_perf_vseq");
    super.new(name);
  endfunction
  task body();
    hostlink_cfg           cfg = p_sequencer.cfg;
    hostlink_scoreboard    sb  = p_sequencer.sb;
    hostlink_cluster_model m   = sb.model;
    realtime     t0, t1;
    int unsigned s0;
    real         cluster, host;
    cfg.p_stall = 0;
    cfg.run_min = run_clocks;
    cfg.run_max = run_clocks;

    // 1. latency
    sb.reset_latency();
    repeat (50) begin
      send(make(CMD_READ, $urandom_range((1 << TILE_W) - 1), $urandom_range(15), '0), 1);
      drain();
    end
    `uvm_info("PERF", $sformatf("READ latency, command taken to result taken: %s host clocks (min / mean / max), host %0.2f ns, cluster %0.2f ns",
                                sb.lat_str(0), cfg.vif.host_ns, cfg.vif.cluster_ns), UVM_NONE)
    sb.lat_on = 1'b0;

    // 2. the example design
    s0 = m.start_clock.size();
    t0 = $realtime;
    for (int n = 0; n < n_cycles; n++) begin
      for (int i = 0; i < n_in; i++) send(make(CMD_WRITE, 0, 16 + i, rand_word()));
      send(make_run(1));
      for (int i = 0; i < n_out; i++) send(make(CMD_READ, 0, 32 + i, '0));
    end
    do host_clocks(1); while (sb.outstanding() > 0);
    t1 = $realtime;
    // from the first start to the last, one simulated cycle per start
    cluster = real'(m.start_clock[m.start_clock.size() - 1] - m.start_clock[s0]) / real'(n_cycles - 1);
    host    = (t1 - t0) / cfg.vif.host_ns / real'(n_cycles);
    `uvm_info("PERF", $sformatf({"%0d simulated cycles of %0d row writes, RUN, %0d row reads, runs of %0d clocks:\n",
      "  cluster clocks per simulated cycle   %0.1f: %0d busy, %0.1f for the writes and reads\n",
      "  host clocks per simulated cycle      %0.1f"},
      n_cycles, n_in, n_out, run_clocks, cluster, run_clocks, cluster - real'(run_clocks), host), UVM_NONE)
    drain();

    // 3. a burst of READs
    s0 = m.read_clock.size();
    repeat (n_burst) send(make(CMD_READ, 0, $urandom_range(15), '0));
    drain();
    cluster = real'(m.read_clock[m.read_clock.size() - 1] - m.read_clock[s0]) / real'(n_burst - 1);
    `uvm_info("PERF", $sformatf("a burst of %0d READs: %0.2f cluster clocks per READ", n_burst, cluster), UVM_NONE)

    // 4. one RUN of many cycles
    s0 = m.start_clock.size();
    send(make_run(n_cycles));
    drain();
    cluster = real'(m.start_clock[m.start_clock.size() - 1] - m.start_clock[s0]) / real'(n_cycles - 1);
    `uvm_info("PERF", $sformatf("one RUN of %0d cycles, runs of %0d clocks: %0.1f cluster clocks per simulated cycle, %0.1f between runs",
                                n_cycles, run_clocks, cluster, cluster - real'(run_clocks)), UVM_NONE)
  endtask
endclass
