// hostlink_regs_closure_test: every sequence of this level in one simulation, so the covergroups
// see everything
class hostlink_regs_closure_vseq extends hostlink_regs_vseq_base;
  `uvm_object_utils(hostlink_regs_closure_vseq)
  function new(string name = "hostlink_regs_closure_vseq");
    super.new(name);
  endfunction
  task body();
    hostlink_regs_cfg          c       = rcfg();
    hostlink_regs_smoke_vseq   smoke   = hostlink_regs_smoke_vseq::type_id::create("smoke");
    hostlink_regs_traffic_vseq traffic = hostlink_regs_traffic_vseq::type_id::create("traffic");
    hostlink_regs_wait_vseq    waits   = hostlink_regs_wait_vseq::type_id::create("wait");
    hostlink_regs_poll_vseq    poll    = hostlink_regs_poll_vseq::type_id::create("poll");
    hostlink_regs_reset_vseq   rst     = hostlink_regs_reset_vseq::type_id::create("reset");
    hostlink_regs_access_vseq  acc     = hostlink_regs_access_vseq::type_id::create("access");
    traffic.n_cmds = n_cmds; poll.n_cmds = n_cmds / 2; acc.n_cmds = n_cmds / 2;
    traffic.unread_max = unread_max; acc.unread_max = unread_max;
    smoke.start(m_sequencer, this);
    c.run_min = 20; c.run_max = 200;
    traffic.start(m_sequencer, this);
    c.run_min = 1; c.run_max = 10;
    waits.start(m_sequencer, this);
    c.run_min = 20; c.run_max = 150;
    poll.start(m_sequencer, this);
    c.run_min = 1; c.run_max = 10;
    acc.start(m_sequencer, this);
    rst.start(m_sequencer, this);
  endtask
endclass
