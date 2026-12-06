// The virtual sequencer: what the sequences need. The stream sequencer is the cpu stream agent's.
class lanesim_vsqr extends uvm_sequencer;
  `uvm_component_utils(lanesim_vsqr)
  lanesim_cfg          cfg;
  cpu_cfg              ccfg;
  cpu_stream_sequencer stream_sqr;
  lanesim_scoreboard   sb;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass
