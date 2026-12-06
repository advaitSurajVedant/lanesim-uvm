// The virtual sequencer: what the sequences need. The stream sequencer is the cpu stream agent's;
// the reference sequencer is the reference agent's.
class lanesim_vsqr extends uvm_sequencer;
  `uvm_component_utils(lanesim_vsqr)
  lanesim_cfg                       cfg;
  cpu_cfg                           ccfg;
  cpu_stream_sequencer              stream_sqr;
  uvm_sequencer #(lanesim_ref_item) ref_sqr;
  lanesim_scoreboard                sb;
  lanesim_coverage                  cov;
  int unsigned                      next_copy = 0;   // the next fresh reference copy

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass
