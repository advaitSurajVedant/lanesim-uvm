// Base test
class isa_base_test extends uvm_test;
  `uvm_component_utils(isa_base_test)
  isa_env      env;
  int unsigned progs = 60;
  int unsigned runs  = 4;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    int unsigned v;
    env = isa_env::type_id::create("env", this);
    if ($value$plusargs("PROGS=%d", v)) progs = v;
    if ($value$plusargs("RUNS=%d", v))  runs  = v;
  endfunction

  // Override: the virtual sequence this test runs.
  virtual function isa_vseq_base make_vseq();
    `uvm_fatal("NOSEQ", "this test does not say what to run")
    return null;
  endfunction

  task run_phase(uvm_phase phase);
    isa_vseq_base vs = make_vseq();
    phase.raise_objection(this);
    `uvm_info("TEST", $sformatf("%s: starting %s", get_type_name(), vs.get_type_name()), UVM_LOW)
    vs.start(env.vsqr);
    #100;
    phase.drop_objection(this);
  endtask
endclass
