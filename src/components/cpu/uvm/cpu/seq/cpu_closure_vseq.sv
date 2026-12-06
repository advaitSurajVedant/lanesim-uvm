// cpu_closure_test: every sequence in one simulation, so the covergroups see everything
class cpu_closure_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_closure_vseq)
  function new(string name = "cpu_closure_vseq");
    super.new(name);
  endfunction
  task body();
    cpu_smoke_vseq     smoke  = cpu_smoke_vseq::type_id::create("smoke");
    cpu_selfcheck_vseq check  = cpu_selfcheck_vseq::type_id::create("selfcheck");
    cpu_ram_vseq       ram    = cpu_ram_vseq::type_id::create("ram");
    cpu_ext_vseq       ext    = cpu_ext_vseq::type_id::create("ext");
    cpu_status_vseq    status = cpu_status_vseq::type_id::create("status");
    cpu_fault_vseq     fault  = cpu_fault_vseq::type_id::create("fault");
    cpu_reset_vseq     rst    = cpu_reset_vseq::type_id::create("reset");
    cpu_stream_vseq       strm     = cpu_stream_vseq::type_id::create("stream");
    ext.count = count;
    strm.count = count;
    smoke.start(m_sequencer, this);
    check.start(m_sequencer, this);
    ram.start(m_sequencer, this);
    ext.start(m_sequencer, this);
    status.start(m_sequencer, this);
    fault.start(m_sequencer, this);
    rst.start(m_sequencer, this);
    strm.start(m_sequencer, this);
  endtask
endclass
