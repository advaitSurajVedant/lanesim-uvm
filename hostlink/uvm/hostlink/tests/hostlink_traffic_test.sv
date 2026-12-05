// H1: random commands with random gaps, random host stalls and runs of random length. error goes
// high in simulated cycle 150, so later RUNs stop after one cycle.
class hostlink_traffic_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_traffic_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_knobs();
    cfg.p_stall = 10; cfg.stall_min = 1; cfg.stall_max = 120;
    cfg.run_min = 1;  cfg.run_max = 120;
    cfg.err_cycles.push_back(150);       // error goes high in simulated cycle 150
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_vseq_base vs = hostlink_vseq_base::type_id::create("vs");
    return vs;
  endfunction
endclass
