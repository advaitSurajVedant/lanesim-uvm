// hostlink_backpressure_test: fill each FIFO and hold it full
//   1. the host stops taking results while READs keep coming: the result FIFO fills, then the
//      return buffer, then READs wait for a slot and the command FIFO fills behind them
//   2. the host stalls often and long on mostly READs
//   3. the cluster is busy for long runs while WRITEs and RUNs keep coming
class hostlink_backpressure_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_backpressure_vseq)
  function new(string name = "hostlink_backpressure_vseq");
    super.new(name);
  endfunction
  task body();
    hostlink_cfg cfg = p_sequencer.cfg;
    int unsigned p0 = cfg.p_stall, s0 = cfg.stall_min, s1 = cfg.stall_max;
    int unsigned r0 = cfg.run_min, r1 = cfg.run_max;

    // 1. the host takes nothing for 400 clocks: one stall starts, no other follows
    cfg.run_min = 1; cfg.run_max = 4;
    cfg.p_stall = 100; cfg.stall_min = 400; cfg.stall_max = 400;
    host_clocks(2);
    cfg.p_stall = 0;
    p_gap = 0;
    w_write = 0; w_run = 10; w_read = 90; w_load = 0;
    traffic(3 * DEPTH);
    drain();

    // 2. long and frequent host stalls, mostly READs
    cfg.p_stall = 30; cfg.stall_min = 8; cfg.stall_max = 60;
    w_write = 20; w_run = 10; w_read = 70; w_load = 0;
    traffic(n_cmds / 2);
    drain();

    // 3. long runs on the cluster
    cfg.p_stall = 0;
    cfg.run_min = 100; cfg.run_max = 250;
    w_write = 45; w_run = 10; w_read = 0; w_load = 45;
    traffic(n_cmds / 2);
    drain();

    cfg.p_stall = p0; cfg.stall_min = s0; cfg.stall_max = s1;
    cfg.run_min = r0; cfg.run_max = r1;
  endtask
endclass
