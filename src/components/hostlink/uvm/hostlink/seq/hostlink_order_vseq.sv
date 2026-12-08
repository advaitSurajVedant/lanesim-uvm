// hostlink_order_test: results in the order of their commands
//   1. READ right behind a WRITE of the same row (the new value), and a READ right before it
//      (the old value), on every tile
//   2. READ, RUN, READ, back to back, with READs in flight before the RUN
//   3. WRITE, READ, RUN, LOAD mixed with no gaps, the host stalling half the time
//   4. RUN and READ mixed, runs of 1 to 60 clocks, gaps
class hostlink_order_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_order_vseq)
  function new(string name = "hostlink_order_vseq");
    super.new(name);
  endfunction
  task body();
    hostlink_cfg cfg = p_sequencer.cfg;
    int unsigned p0 = cfg.p_stall, s0 = cfg.stall_min, s1 = cfg.stall_max;
    int unsigned r0 = cfg.run_min, r1 = cfg.run_max;

    // 1. a READ on each side of a WRITE of the same row, no gaps
    cfg.run_min = 1; cfg.run_max = 10;
    for (int t = 0; t < (1 << TILE_W); t++) begin
      int unsigned row = $urandom_range((1 << ROWF_W) - 1);
      send(make(CMD_READ, t, row, '0));
      send(make(CMD_WRITE, t, row, rand_word()));
      send(make(CMD_READ, t, row, '0));
      send(make(CMD_WRITE, t, row, rand_word()));
      send(make(CMD_WRITE, t, row, rand_word()));
      send(make(CMD_READ, t, row, '0));
    end
    drain();

    // 2. READ, RUN, READ: the RUN waits for the READs before it, the READ after it waits for it
    for (int i = 0; i < 20; i++) begin
      int unsigned k = $urandom_range(6, 1);
      repeat (k) send(rand_cmd_of(CMD_READ));
      send(make_run($urandom_range(3, 1)));
      repeat (k) send(rand_cmd_of(CMD_READ));
    end
    drain();

    // 3. all four commands, no gaps, a slow host
    cfg.p_stall = 50; cfg.stall_min = 5; cfg.stall_max = 40;
    p_gap = 0;
    w_write = 30; w_run = 15; w_read = 40; w_load = 15;
    traffic(n_cmds / 2);
    drain();

    // 4. RUN and READ mixed, runs of very different lengths
    cfg.run_min = 1;  cfg.run_max = 60;
    w_write = 10; w_run = 45; w_read = 45; w_load = 0;
    p_gap = 10;
    traffic(n_cmds / 2);
    drain();
    cfg.p_stall = p0; cfg.stall_min = s0; cfg.stall_max = s1;
    cfg.run_min = r0; cfg.run_max = r1;
  endtask
endclass
