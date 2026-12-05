// hostlink_closure_test: every sequence in one simulation, so the covergroups see everything
class hostlink_closure_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_closure_vseq)
  function new(string name = "hostlink_closure_vseq");
    super.new(name);
  endfunction
  task body();
    hostlink_smoke_vseq        smoke = hostlink_smoke_vseq::type_id::create("smoke");
    hostlink_vseq_base         rnd   = hostlink_vseq_base::type_id::create("traffic");
    hostlink_ratio_vseq        ratio = hostlink_ratio_vseq::type_id::create("ratio");
    hostlink_backpressure_vseq bp    = hostlink_backpressure_vseq::type_id::create("backpressure");
    hostlink_cmds_vseq         cmds  = hostlink_cmds_vseq::type_id::create("cmds");
    hostlink_order_vseq        order = hostlink_order_vseq::type_id::create("order");
    hostlink_reset_vseq        rst   = hostlink_reset_vseq::type_id::create("reset");
    hostlink_burst_vseq        burst = hostlink_burst_vseq::type_id::create("burst");
    hostlink_run_vseq          run   = hostlink_run_vseq::type_id::create("run");
    hostlink_load_vseq         load  = hostlink_load_vseq::type_id::create("load");
    rnd.n_cmds = n_cmds; ratio.n_cmds = n_cmds; bp.n_cmds = n_cmds;
    cmds.n_cmds = n_cmds; order.n_cmds = n_cmds;
    smoke.start(m_sequencer, this);
    rnd.start(m_sequencer, this);
    ratio.start(m_sequencer, this);
    bp.start(m_sequencer, this);
    cmds.start(m_sequencer, this);
    order.start(m_sequencer, this);
    burst.start(m_sequencer, this);
    run.start(m_sequencer, this);
    load.start(m_sequencer, this);
    rst.start(m_sequencer, this);
  endtask
endclass
