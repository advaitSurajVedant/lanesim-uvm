// L1: the image of cfg.tiles tiles, 8 steps of 1 cycle.
class ls_smoke_test extends lanesim_base_test;
  `uvm_component_utils(ls_smoke_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function lanesim_vseq_base make_vseq();
    return lanesim_vseq_base::type_id::create("vseq");
  endfunction
endclass
