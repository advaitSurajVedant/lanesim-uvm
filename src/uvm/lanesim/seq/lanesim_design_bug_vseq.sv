// L6: the image of acc_checked around the accumulator with a planted bug (reset only with en = 1),
// split over 2 tiles. Its own checks must fire: code 4, at any step.
class lanesim_design_bug_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_design_bug_vseq)
  function new(string name = "lanesim_design_bug_vseq");
    super.new(name);
  endfunction
  task body();
    int idx;
    run(image("accbug2"), seed, 16, 4, fail("acc_bug", 4), idx);
  endtask
endclass
