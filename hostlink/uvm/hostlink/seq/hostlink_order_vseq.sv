// hostlink_order_test: RUN and READ mixed, runs of very different lengths, a slow host
class hostlink_order_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_order_vseq)
  function new(string name = "hostlink_order_vseq");
    super.new(name);
  endfunction
  task body();
    hostlink_cfg cfg = p_sequencer.cfg;
    int unsigned p0 = cfg.p_stall, s0 = cfg.stall_min, s1 = cfg.stall_max;
    int unsigned r0 = cfg.run_min, r1 = cfg.run_max;
    cfg.p_stall = 50; cfg.stall_min = 5; cfg.stall_max = 40;
    cfg.run_min = 1;  cfg.run_max = 60;
    w_write = 10; w_run = 45; w_read = 45; w_load = 0;
    p_gap = 10;
    traffic(n_cmds);
    drain();
    cfg.p_stall = p0; cfg.stall_min = s0; cfg.stall_max = s1;
    cfg.run_min = r0; cfg.run_max = r1;
  endtask
endclass
