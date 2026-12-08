// hostlink_burst_test: READ bursts of 1 to 40, back to back
//   1. the host takes every result at once: one READ per cluster clock (a_read_rate checks it,
//      and the sequence counts the cluster clocks from the first row_re to the last)
//   2. the same bursts with the host stalling: READs wait for slots in the return buffer
class hostlink_burst_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_burst_vseq)
  function new(string name = "hostlink_burst_vseq");
    super.new(name);
  endfunction

  task burst(int unsigned n);
    for (int i = 0; i < n; i++) send(rand_cmd_of(CMD_READ));
  endtask

  task body();
    hostlink_cfg           cfg = p_sequencer.cfg;
    hostlink_cluster_model m   = p_sequencer.sb.model;
    int unsigned p0 = cfg.p_stall, s0 = cfg.stall_min, s1 = cfg.stall_max;
    int unsigned slow = 0;

    // rows to read
    for (int r = 0; r < 16; r++) send(make(CMD_WRITE, $urandom_range((1 << TILE_W) - 1), r, rand_word()));
    drain();

    // 1. host takes at once
    cfg.p_stall = 0;
    for (int n = 1; n <= 40; n++) begin
      int unsigned r0 = m.read_clock.size();
      burst(n);
      drain();
      // n READs in n cluster clocks, the host clock being as fast as the cluster clock
      if (m.read_clock[m.read_clock.size() - 1] - m.read_clock[r0] != longint'(n - 1)) slow++;
    end
    if (slow > 0)
      `uvm_error("BURST", $sformatf("%0d of 40 bursts took more than one cluster clock per READ", slow))
    else
      `uvm_info("BURST", "40 of 40 bursts: one READ per cluster clock", UVM_LOW)

    // 2. host stalls
    cfg.p_stall = 30; cfg.stall_min = 4; cfg.stall_max = 40;
    for (int n = 1; n <= 40; n++) begin
      burst(n);
      if (n % 8 == 0) drain();
    end
    send(make_run(1));
    drain();
    cfg.p_stall = p0; cfg.stall_min = s0; cfg.stall_max = s1;
  endtask
endclass
