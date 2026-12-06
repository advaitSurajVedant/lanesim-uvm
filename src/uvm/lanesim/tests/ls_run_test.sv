// L2: 8 steps of 1 to 16 cycles; prints the counters.
class ls_run_test extends lanesim_base_test;
  `uvm_component_utils(ls_run_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_knobs();
    cfg.counters = 1'b1;
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_run_vseq::type_id::create("vseq");
  endfunction
endclass
