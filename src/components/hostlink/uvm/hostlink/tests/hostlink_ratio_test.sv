// H2: random traffic at clock ratios 1:4, 1:2, 1:1, 2:1, 4:1 and two unrelated ones.
class hostlink_ratio_test extends hostlink_base_test;
  `uvm_component_utils(hostlink_ratio_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function void set_knobs();
    cfg.p_stall = 10; cfg.stall_min = 1; cfg.stall_max = 24;
    cfg.run_min = 1;  cfg.run_max = 30;
  endfunction
  function hostlink_vseq_base make_vseq();
    hostlink_ratio_vseq vs = hostlink_ratio_vseq::type_id::create("vs");
    return vs;
  endfunction
endclass
