// Virtual sequencer: where the test's sequences run. It holds the agent's sequencer and the
// scoreboard (so a sequence can name the program in the scoreboard's messages).
class isa_vsqr extends uvm_sequencer;
  `uvm_component_utils(isa_vsqr)
  tile_sequencer sqr;
  isa_scoreboard sb;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass
