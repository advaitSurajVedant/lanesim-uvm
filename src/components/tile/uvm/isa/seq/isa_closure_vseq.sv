// isa_closure_test: every sequence in one simulation, so the covergroups see everything
class isa_closure_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_closure_vseq)
  int unsigned n_progs = 60;
  function new(string name = "isa_closure_vseq");
    super.new(name);
  endfunction
  task body();
    isa_smoke_vseq  smoke  = isa_smoke_vseq::type_id::create("smoke");
    isa_bypass_vseq bypass = isa_bypass_vseq::type_id::create("bypass");
    isa_short_vseq  short_ = isa_short_vseq::type_id::create("short");
    isa_random_vseq rnd    = isa_random_vseq::type_id::create("random");
    isa_random_vseq haz    = isa_random_vseq::type_id::create("hazard");
    isa_random_vseq ffw    = isa_random_vseq::type_id::create("ffbase");
    isa_host_vseq   host   = isa_host_vseq::type_id::create("host");
    isa_port_vseq   port   = isa_port_vseq::type_id::create("port");
    isa_dist_vseq   dist_  = isa_dist_vseq::type_id::create("dist");
    isa_error_vseq  err    = isa_error_vseq::type_id::create("error");
    isa_top_vseq    top;                // created last: a new object takes a seed from this thread
    rnd.n_progs  = n_progs;
    haz.n_progs  = n_progs;
    dist_.n_progs = n_progs;
    haz.min_hazard = 70;
    haz.max_nop    = 5;
    ffw.n_progs    = FF_WALK_PROGS;
    ffw.n_runs     = 1;
    ffw.ff_walk    = 1'b1;
    smoke.start(m_sequencer, this);
    bypass.start(m_sequencer, this);
    short_.start(m_sequencer, this);
    rnd.start(m_sequencer, this);
    haz.start(m_sequencer, this);
    ffw.start(m_sequencer, this);
    host.start(m_sequencer, this);
    port.start(m_sequencer, this);
    dist_.start(m_sequencer, this);     // resets around each of its programs
    err.start(m_sequencer, this);       // the error flag is sticky until reset
    reset();                            // added last, so everything before runs as it did
    top = isa_top_vseq::type_id::create("top");
    top.start(m_sequencer, this);
  endtask
endclass
