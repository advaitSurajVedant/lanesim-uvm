// rows_closure_test: every sequence in one simulation, so the covergroups see everything
class rows_closure_vseq extends rows_vseq_base;
  `uvm_object_utils(rows_closure_vseq)
  int unsigned n_sets = 20;
  function new(string name = "rows_closure_vseq");
    super.new(name);
  endfunction
  task body();
    rows_smoke_vseq   smoke  = rows_smoke_vseq::type_id::create("smoke");
    rows_random_vseq  rnd    = rows_random_vseq::type_id::create("random");
    rows_host_vseq    host   = rows_host_vseq::type_id::create("host");
    rows_length_vseq  length = rows_length_vseq::type_id::create("length");
    rows_xchg_vseq    xchg   = rows_xchg_vseq::type_id::create("xchg");
    rows_stall_vseq   stall  = rows_stall_vseq::type_id::create("stall");
    rows_missing_vseq miss;                 // made after stall: earlier sets stay as they were
    rows_error_vseq   err    = rows_error_vseq::type_id::create("error");
    rnd.n_sets = n_sets;
    smoke.start(m_sequencer, this);
    rnd.start(m_sequencer, this);
    host.start(m_sequencer, this);
    length.start(m_sequencer, this);
    xchg.start(m_sequencer, this);
    stall.start(m_sequencer, this);
    miss = rows_missing_vseq::type_id::create("missing");
    miss.start(m_sequencer, this);
    err.start(m_sequencer, this);           // last: it resets the cluster between causes
  endtask
endclass
