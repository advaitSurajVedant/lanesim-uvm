// One simulated cycle of one reference copy. The sequence sets copy, cycle, step and the inputs;
// the monitor's copy also has the outputs before the edge and every flip-flop before and after it.
// Values are lane-packed: bit l of a word is lane l.
class lanesim_ref_item extends uvm_sequence_item;
  `uvm_object_utils(lanesim_ref_item)
  int unsigned  copy;                    // which reference copy (tb_lanesim_top, REF_COPIES)
  int unsigned  cyc;                     // simulated cycle of the run, from 0
  int unsigned  step;                    // the plan's step, from 1
  lanesim_in_t  in_bits;
  // from the monitor
  lanesim_out_t out_bits;                // outputs at the edge (before it)
  logic [63:0]  ff_pre  [NFF];           // flip-flops before the edge
  logic [63:0]  ff_post [NFF];           // flip-flops after the edge

  function new(string name = "lanesim_ref_item");
    super.new(name);
  endfunction

  function string convert2string();
    return $sformatf("copy %0d, cycle %0d, step %0d", copy, cyc, step);
  endfunction
endclass
