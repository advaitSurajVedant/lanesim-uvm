// Smoke: 10 simulated cycles of the 8 lane tests, 8 lanes each.
class sys_smoke_test extends system_base_test;
  `uvm_component_utils(sys_smoke_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
    n_cycles = 10;
  endfunction
  function system_vseq_base make_vseq();
    system_vseq_base vs = system_vseq_base::type_id::create("vseq");
    return vs;
  endfunction
endclass
