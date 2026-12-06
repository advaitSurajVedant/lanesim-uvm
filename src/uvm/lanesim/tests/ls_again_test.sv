// L3: the same value for the same stream after a reset, another for another seed.
class ls_again_test extends lanesim_base_test;
  `uvm_component_utils(ls_again_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_again_vseq::type_id::create("vseq");
  endfunction
endclass
