// hostlink_reset_test: reset while commands and results are queued, then traffic that must come
// through exact. The cluster has 14 tiles here, so commands for tiles 14 and 15 set error, and a
// reset must clear it (and cycles) again.
class hostlink_reset_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_reset_vseq)
  int unsigned n_resets = 8;
  function new(string name = "hostlink_reset_vseq");
    super.new(name);
  endfunction
  task body();
    hostlink_cfg cfg = p_sequencer.cfg;
    int unsigned p0 = cfg.p_stall, s0 = cfg.stall_min, s1 = cfg.stall_max;
    int unsigned r0 = cfg.run_min, r1 = cfg.run_max, t0 = cfg.tiles;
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
      traffic(20);
      drain();
    end
    cfg.tiles   = t0;
    cfg.p_stall = p0; cfg.stall_min = s0; cfg.stall_max = s1;
    cfg.run_min = r0; cfg.run_max = r1;
  endtask
endclass
