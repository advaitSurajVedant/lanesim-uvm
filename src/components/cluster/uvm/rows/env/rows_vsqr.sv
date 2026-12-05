// Virtual sequencer: where the test's sequences run. It holds the agent's sequencer and the
// scoreboard (so a sequence can name what it runs in the scoreboard's messages).
class rows_vsqr extends uvm_sequencer;
  `uvm_component_utils(rows_vsqr)
  cluster_sequencer sqr;
  rows_scoreboard   sb;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass
