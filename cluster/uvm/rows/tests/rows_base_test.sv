// Base test
class rows_base_test extends uvm_test;
  `uvm_component_utils(rows_base_test)
  rows_env     env;
  int unsigned progs = 20;            // +PROGS=n: sets of programs for the random tests
  int unsigned runs  = 3;             // +RUNS=n: runs per set

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    int unsigned v;
    env = rows_env::type_id::create("env", this);
    if ($value$plusargs("PROGS=%d", v)) progs = v;
    if ($value$plusargs("RUNS=%d", v))  runs  = v;
  endfunction

  // Override: the virtual sequence this test runs.
  virtual function rows_vseq_base make_vseq();
    `uvm_fatal("NOSEQ", "this test does not say what to run")
    return null;
  endfunction

  task run_phase(uvm_phase phase);
    rows_vseq_base vs = make_vseq();
    phase.raise_objection(this);
    `uvm_info("TEST", $sformatf("%s: starting %s on %0d tiles", get_type_name(), vs.get_type_name(),
                                TILES), UVM_LOW)
    vs.start(env.vsqr);
    #100;
    phase.drop_objection(this);
  endtask

  // Hit count of a cover point of cluster_sva, the bound assertions (0 if never hit).
  function int unsigned sva_count(string name);
    int unsigned n = 0;
    void'(uvm_config_db #(int unsigned)::get(null, "cluster_sva", name, n));
    return n;
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("SVA_COVERS", $sformatf("cluster_sva cover hits: c_tile_access_before_start %0d, c_tile_error_in_run %0d, c_tile_error_at_done %0d",
                                      sva_count("c_tile_access_before_start"), sva_count("c_tile_error_in_run"),
                                      sva_count("c_tile_error_at_done")), UVM_LOW)
  endfunction
endclass
