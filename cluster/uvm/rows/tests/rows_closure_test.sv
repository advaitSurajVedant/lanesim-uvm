class rows_closure_test extends rows_base_test;
  `uvm_component_utils(rows_closure_test)
  string sva_covers [] = '{"c_tile_access_before_start", "c_tile_error_in_run"};
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function rows_vseq_base make_vseq();
    rows_closure_vseq vs = rows_closure_vseq::type_id::create("closure");
    vs.n_sets = progs;
    return vs;
  endfunction
  function void check_phase(uvm_phase phase);
    cluster_agent_cfg cfg;
    if (env.cov.total() < 100.0)
      `uvm_error("COVERAGE", "the full set of sequences did not close coverage: see the report")
    // The cover points of cluster_sva the test plan lists: each must be hit
    foreach (sva_covers[i])
      if (sva_count(sva_covers[i]) == 0)
        `uvm_error("COVERAGE", $sformatf("cluster_sva cover point %s was never hit", sva_covers[i]))
    // A tile_error in the clock of tile_done: the responder makes one. A real tile raises error
    // in the clock of its faulty instruction, so with real tiles it is not required.
    if (!uvm_config_db #(cluster_agent_cfg)::get(this, "env", "cfg", cfg))
      `uvm_fatal("NOCFG", "cluster_agent_cfg not set")
    if (cfg.tile_responder && sva_count("c_tile_error_at_done") == 0)
      `uvm_error("COVERAGE", "cluster_sva cover point c_tile_error_at_done was never hit")
  endfunction
endclass
