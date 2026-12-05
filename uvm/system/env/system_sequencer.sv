// The controller's sequencer. The system's sequences run here; it holds what they need: the
// configurations, the lane stimulus the test made, the controller (to count cycles) and the perf
// counter.
class system_sequencer extends uvm_sequencer #(cycle_item);
  `uvm_component_utils(system_sequencer)
  system_cfg        cfg;
  hostlink_cfg      hcfg;
  lane_stim         stims [LANES];
  system_controller ctrl;
  system_perf       perf;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
endclass
