// Measurements: cluster clocks per simulated cycle of the lane stimulus, one RUN of 1 per cycle
// (110 cycles, the last 100 counted), then inside one RUN of 100. No stalls, no gaps.
class system_perf_vseq extends system_vseq_base;
  `uvm_object_utils(system_perf_vseq)

  function new(string name = "system_perf_vseq");
    super.new(name);
  endfunction

  task body();
    system_perf  perf = p_sequencer.perf;
    int unsigned base = p_sequencer.ctrl.cycles_sent;
    real         running, per_cycle;
    chunk(10);
    drain();
    perf.clear();
    fork
      chunk(110);
      begin
        wait (p_sequencer.ctrl.cycles_sent >= base + 20);
        p_sequencer.cfg.perf_on = 1'b1;
      end
    join
    drain();
    p_sequencer.cfg.perf_on = 1'b0;
    running   = perf.running();
    per_cycle = perf.per_cycle();
    `uvm_info("PERF", $sformatf("one RUN of 1 per simulated cycle, %0d cycles: %0.1f cluster clocks running + %0.1f host I/O = %0.1f",
                                perf.n_periods, running, per_cycle - running, per_cycle), UVM_NONE)
    `uvm_info("CLOCKS", $sformatf("tile clocks per simulated cycle: %0.1f running the program, %0.1f with host I/O",
                                  running, per_cycle), UVM_NONE)
    perf.clear();
    p_sequencer.cfg.perf_on = 1'b1;
    begin
      system_cycle_item it = item(SYS_CYCLE);
      foreach (it.in_vec[i]) it.in_vec[i] = p_sequencer.stims[i].next(1);
      it.n_run = 100;
      send_item(it);
    end
    drain();
    p_sequencer.cfg.perf_on = 1'b0;
    `uvm_info("PERF", $sformatf("one RUN of 100: %0.2f cluster clocks per simulated cycle, %0.1f running each",
                                perf.per_run_in_one(100), perf.running()), UVM_NONE)
  endtask
endclass
