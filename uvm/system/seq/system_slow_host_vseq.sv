// A slow host: it takes results with stalls of 1 to 120 host clocks (30% chance per clock) and
// leaves gaps of 1 to 20 host clocks before 40% of its commands.
class system_slow_host_vseq extends system_vseq_base;
  `uvm_object_utils(system_slow_host_vseq)

  function new(string name = "system_slow_host_vseq");
    super.new(name);
  endfunction

  task body();
    int unsigned p_stall = p_sequencer.hcfg.p_stall, s_min = p_sequencer.hcfg.stall_min;
    int unsigned s_max = p_sequencer.hcfg.stall_max, p_gap = p_sequencer.cfg.p_gap;
    int unsigned g_max = p_sequencer.cfg.gap_max;
    p_sequencer.hcfg.p_stall   = 30;
    p_sequencer.hcfg.stall_min = 1;
    p_sequencer.hcfg.stall_max = 120;
    p_sequencer.cfg.p_gap      = 40;
    p_sequencer.cfg.gap_max    = 20;
    chunk(n_cycles);
    drain();
    p_sequencer.hcfg.p_stall   = p_stall;
    p_sequencer.hcfg.stall_min = s_min;
    p_sequencer.hcfg.stall_max = s_max;
    p_sequencer.cfg.p_gap      = p_gap;
    p_sequencer.cfg.gap_max    = g_max;
  endtask
endclass
