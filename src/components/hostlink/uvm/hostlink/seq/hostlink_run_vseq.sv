// hostlink_run_test: RUN with a count
//   1. N = 0, 1, 2 and many (up to 200), runs of 1 to 12 clocks
//   2. error goes high in the first, a middle and the last cycle of a RUN: it stops there
//   3. RUN right behind READs (it waits for them) and right behind a WRITE (it does not wait)
//   4. error already high before the RUN: it runs one cycle and stops; N = 0 answers with it
// error stays high until reset, so each case of 2 and 4 ends with a reset.
// Knob long_n > 0 runs only this instead: after a reset, one RUN of long_n cycles of 1 clock each,
// then a READ. With long_n >= 65,536 the cluster's cycles count passes 2^16, so bits 0 to 15 of
// cycles rise and fall (hostlink_cycles_test).
class hostlink_run_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_run_vseq)
  int unsigned long_n = 0;
  function new(string name = "hostlink_run_vseq");
    super.new(name);
  endfunction

  // the cluster's cycles count now, as the reference has it
  function int unsigned cycles_now();
    return p_sequencer.sb.ref_cycles;
  endfunction

  // a RUN of n whose cycle k (1 = the first) sets error, then a reset
  task run_error_at(int unsigned n, int unsigned k);
    p_sequencer.cfg.err_cycles.delete();
    p_sequencer.cfg.err_cycles.push_back(cycles_now() + k);
    send(make_run(n));
    send(rand_cmd_of(CMD_READ));
    drain();
    p_sequencer.cfg.err_cycles.delete();
    pulse_reset();
  endtask

  task long_run();
    hostlink_cfg cfg = p_sequencer.cfg;
    int unsigned r0 = cfg.run_min, r1 = cfg.run_max;
    pulse_reset();
    cfg.run_min = 1; cfg.run_max = 1;
    send(make_run(long_n));
    send(rand_cmd_of(CMD_READ));
    drain();
    cfg.run_min = r0; cfg.run_max = r1;
  endtask

  task body();
    hostlink_cfg cfg = p_sequencer.cfg;
    int unsigned r0 = cfg.run_min, r1 = cfg.run_max, t0 = cfg.tiles;
    int unsigned ns [6] = '{0, 1, 2, 3, 9, 10};
    if (long_n > 0) begin
      long_run();
      return;
    end
    cfg.run_min = 1; cfg.run_max = 12;

    // 1. counts
    foreach (ns[i]) begin
      send(make_run(ns[i]));
      send(make_run(ns[i]));
      send(rand_cmd_of(CMD_READ));
    end
    send(make_run(200));
    send(make_run(0));
    send(make_run(57));
    drain();

    // 2. error in the first, a middle and the last cycle
    run_error_at(1, 1);
    run_error_at(5, 1);
    run_error_at(5, 3);
    run_error_at(5, 5);
    run_error_at(40, 20);
    run_error_at(40, 40);

    // 3. RUN behind READs, behind a WRITE, behind a WRITE of a READ's row
    for (int i = 0; i < 20; i++) begin
      int unsigned row = $urandom_range(15);
      repeat ($urandom_range(6, 1)) send(rand_cmd_of(CMD_READ));
      send(make_run(rand_n()));
      send(make(CMD_WRITE, $urandom_range(15), row, rand_word()));
      send(make_run($urandom_range(3, 1)));
      send(make(CMD_WRITE, $urandom_range(15), row, rand_word()));
      send(make_run(0));
    end
    drain();

    // 4. error high before the RUN: a WRITE of a tile the cluster does not have sets it
    cfg.tiles = 14;
    for (int i = 0; i < 4; i++) begin
      send(make(CMD_WRITE, 15, $urandom_range(15), rand_word()));
      send(make_run(i == 0 ? 0 : 1 + 4 * i));
      send(make_run(3));
      send(make_run(0));
      drain();
      pulse_reset();
    end
    cfg.tiles = t0;
    send(make_run(2));
    drain();
    cfg.run_min = r0; cfg.run_max = r1;
  endtask
endclass
