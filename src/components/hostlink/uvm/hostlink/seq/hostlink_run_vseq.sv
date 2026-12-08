// hostlink_run_test: RUN with a count
//   1. N = 0, 1, 2 and many (up to 200), runs of 1 to 12 clocks
//   2. error goes high in the first, a middle and the last cycle of a RUN: it stops there
//   3. RUN right behind READs (it waits for them) and right behind a WRITE (it does not wait)
//   4. error already high before the RUN: it runs one cycle and stops; N = 0 answers with it
// error stays high until reset, so each case of 2 and 4 ends with a reset.
// Knob cycles_walk = 1 runs only this instead (hostlink_cycles_test): resets of the cluster with
// its count starting from chosen values (cfg.cycles_at_reset), each followed by short RUNs, so
// that every bit of the cycles input rises and falls in a RUN result and the count wraps from
// 32'hffff_ffff to 0 once. The scoreboard checks every RUN result as always.
class hostlink_run_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_run_vseq)
  bit          cycles_walk = 1'b0;
  // count at the cluster's reset, then the RUNs after it. 0 -> ffff_fff0 raises bits 4 to 31; the
  // RUN of 20 takes bits 0 to 3 up and down and wraps past 0, so bits 4 to 31 fall. The alternating
  // values set each bit apart from its neighbours (a swapped or tied pair of bits shows)
  logic [31:0] walk_start [5] = '{32'h0000_0000, 32'hffff_fff0, 32'h5555_5554, 32'haaaa_aaa8,
                                  32'h0000_0000};
  int unsigned walk_n     [5] = '{3, 20, 3, 3, 3};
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

  task walk_cycles();
    hostlink_cfg cfg = p_sequencer.cfg;
    logic [31:0] c0 = cfg.cycles_at_reset;
    foreach (walk_start[i]) begin
      cfg.cycles_at_reset = walk_start[i];
      pulse_reset();
      send(make_run(1));
      send(make_run(walk_n[i]));
      send(make_run(0));
      send(rand_cmd_of(CMD_READ));
      drain();
    end
    cfg.cycles_at_reset = c0;
  endtask

  task body();
    hostlink_cfg cfg = p_sequencer.cfg;
    int unsigned r0 = cfg.run_min, r1 = cfg.run_max, t0 = cfg.tiles;
    int unsigned ns [6] = '{0, 1, 2, 3, 9, 10};
    if (cycles_walk) begin
      walk_cycles();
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
      send(make(CMD_WRITE, $urandom_range((1 << TILE_W) - 1), row, rand_word()));
      send(make_run($urandom_range(3, 1)));
      send(make(CMD_WRITE, $urandom_range((1 << TILE_W) - 1), row, rand_word()));
      send(make_run(0));
    end
    drain();

    // 4. error high before the RUN: a WRITE of a tile the cluster does not have sets it
    cfg.tiles = 14;
    for (int i = 0; i < 4; i++) begin
      send(make(CMD_WRITE, (1 << TILE_W) - 1, $urandom_range(15), rand_word()));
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
