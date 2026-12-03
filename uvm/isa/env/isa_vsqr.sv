// Environment and virtual sequencer
class isa_vsqr extends uvm_sequencer;
  `uvm_component_utils(isa_vsqr)
  tile_sequencer sqr_v0, sqr_v1;
  isa_scoreboard sb;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass
