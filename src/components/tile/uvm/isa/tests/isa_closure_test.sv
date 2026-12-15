class isa_closure_test extends isa_base_test;
  `uvm_component_utils(isa_closure_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function isa_vseq_base make_vseq();
    isa_closure_vseq vs = isa_closure_vseq::type_id::create("closure");
    vs.n_progs = progs;
    return vs;
  endfunction
  function void check_phase(uvm_phase phase);
    if (env.cov.cg_raw.get_coverage() < 100.0 || env.cov.cg_instr.get_coverage() < 100.0 ||
        env.cov.cg_run.get_coverage() < 100.0 || env.cov.cg_port.get_coverage() < 100.0 ||
        env.cov.cg_ff_base.get_coverage() < 100.0 || env.cov.cg_top_row.get_coverage() < 100.0 ||
        env.cov.cg_top_run.get_coverage() < 100.0 || env.cov.cg_cmp.get_coverage() < 100.0)
      `uvm_error("COVERAGE", "the full set of sequences did not close coverage: see the report")
  endfunction
endclass
