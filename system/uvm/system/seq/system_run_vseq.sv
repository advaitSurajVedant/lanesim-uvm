// RUN with a count: every simulated cycle of the lane stimulus is one RUN of N = 1 to 20, chosen
// at random, with its inputs held for all N cycles.
class system_run_vseq extends system_vseq_base;
  `uvm_object_utils(system_run_vseq)

  function new(string name = "system_run_vseq");
    super.new(name);
  endfunction

  task body();
    p_sequencer.cfg.run_n_min = 1;
    p_sequencer.cfg.run_n_max = 20;
    chunk(n_cycles);
    p_sequencer.cfg.run_n_max = 1;
  endtask
endclass
