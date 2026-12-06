// Virtual sequencer: where the test's sequences run. It holds the configuration (knobs, the
// interface for reset and program loading), the bus responder (for the mailbox), the stream
// sequencer (the words of the input stream) and the scoreboard (to load the model's RAM and to
// count the runs).
class cpu_vsqr extends uvm_sequencer;
  `uvm_component_utils(cpu_vsqr)
  cpu_cfg           cfg;
  cpu_bus_responder resp;
  cpu_stream_sequencer strm;
  cpu_scoreboard    sb;
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass
