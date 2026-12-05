// Virtual sequencer: where the test's sequences run. It holds the command sequencer, the
// configuration (knobs, clock periods, reset) and the scoreboard (to wait until all is checked).
class hostlink_vsqr extends uvm_sequencer;
  `uvm_component_utils(hostlink_vsqr)
  hostlink_cmd_sequencer cmd_sqr;
  hostlink_cfg           cfg;
  hostlink_scoreboard    sb;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass
