// hostlink_reset_test: reset during traffic, then traffic that must come through exact
//   1. reset while both FIFOs hold words, 8 times. The cluster has 14 tiles here, so commands for
//      tiles 14 and 15 set error, and a reset must clear it (and cycles) again
//   2. reset during a RUN of many cycles; the cluster keeps its own reset, so its run goes on and
//      the executor waits for it
//   3. reset with READs in flight, with a short pulse, so their answers arrive after the release;
//      the cluster keeps its own reset
//   4. reset with results in the return buffer: the host takes nothing, so the result FIFO and
//      then the return buffer fill
class hostlink_reset_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_reset_vseq)
  int unsigned n_resets = 8;
  function new(string name = "hostlink_reset_vseq");
    super.new(name);
  endfunction

  // exact traffic after a reset
  task after();
    traffic(20);
    send(make_run(2));
    drain();
  endtask

  task body();
    hostlink_cfg cfg = p_sequencer.cfg;
    int unsigned p0 = cfg.p_stall, s0 = cfg.stall_min, s1 = cfg.stall_max;
    int unsigned r0 = cfg.run_min, r1 = cfg.run_max, t0 = cfg.tiles;
    int unsigned pg = p_gap;

    // 1. both FIFOs hold words
    cfg.tiles   = 14;
    cfg.p_stall = 40; cfg.stall_min = 10; cfg.stall_max = 40;
    cfg.run_min = 10; cfg.run_max = 60;
    p_gap = 10;
    repeat (n_resets) begin
      fork
        traffic(60);
        begin
          // wait until both FIFOs hold words (or give up after 3,000 host clocks)
          for (int i = 0; i < 3000; i++) begin
            host_clocks(1);
            if (cfg.vif.cmdq_words > 1 && cfg.vif.rspq_words > 1) break;
          end
          pulse_reset();
        end
      join
      after();
    end
    cfg.tiles   = t0;
    cfg.p_stall = 0;
    p_gap = 0;

    // 2. during a RUN of 30 cycles, at a different cycle each time. First a reset that clears the
    //    error left by part 1, so the RUN does not stop after its first cycle
    pulse_reset();
    cfg.cluster_reset = 1'b0;
    cfg.run_min = 10; cfg.run_max = 30;
    for (int i = 0; i < 4; i++) begin
      int unsigned c0 = p_sequencer.sb.model.start_clock.size();
      send(make_run(30));
      send(rand_cmd_of(CMD_READ));
      wait (p_sequencer.sb.model.start_clock.size() >= c0 + 3 + 6 * i);
      cluster_clocks($urandom_range(20));
      pulse_reset();
      after();
    end

    // 3. READs in flight, a reset pulse of half a cluster clock
    cfg.run_min = 1; cfg.run_max = 10;
    for (int i = 0; i < 6; i++) begin
      int unsigned q0 = p_sequencer.sb.model.read_clock.size();
      fork
        repeat (12) send(rand_cmd_of(CMD_READ));
        begin
          wait (p_sequencer.sb.model.read_clock.size() >= q0 + 2 + i);
          pulse_reset(0.5);
        end
      join
      after();
    end
    cfg.cluster_reset = 1'b1;

    // 4. results waiting in the return buffer: the host takes nothing for 200 clocks
    for (int i = 0; i < 3; i++) begin
      cfg.p_stall = 100; cfg.stall_min = 200; cfg.stall_max = 200;
      host_clocks(2);
      cfg.p_stall = 0;
      fork
        repeat (DEPTH + RB_DEPTH + 4) send(rand_cmd_of(CMD_READ));
        begin
          wait (cfg.vif.rb_words >= 2 + 2 * i);
          pulse_reset();
        end
      join
      after();
    end

    cfg.p_stall = p0; cfg.stall_min = s0; cfg.stall_max = s1;
    cfg.run_min = r0; cfg.run_max = r1;
    p_gap = pg;
  endtask
endclass
