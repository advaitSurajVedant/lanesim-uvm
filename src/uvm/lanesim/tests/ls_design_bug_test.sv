// L6: a design's own check reaches the pins.
class ls_design_bug_test extends lanesim_base_test;
  `uvm_component_utils(ls_design_bug_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_design_bug_vseq::type_id::create("vseq");
  endfunction
endclass
