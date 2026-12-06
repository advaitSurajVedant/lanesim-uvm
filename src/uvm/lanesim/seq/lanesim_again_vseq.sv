// L3: the same stream three times, with a reset before each. Run 0 back to back; run 1 the same
// image and plan with random gaps of 1 to 200 clocks before 30 % of the words: the same value;
// run 2 another seed, with the same gaps: another value. The RAM is not reloaded between the runs. Between two
// reads the firmware passes the word on to the hostlink (3 bus stores for a LOAD), so a gap of a
// few clocks ends before the next read and never makes it wait (planted bug 7 needs the long gaps).
class lanesim_again_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_again_vseq)
  function new(string name = "lanesim_again_vseq");
    super.new(name);
  endfunction
  task body();
    lanesim_image  img = image($sformatf("acc%0d", p_sequencer.cfg.tiles));
    lanesim_expect e;
    int            first, idx;
    p_sequencer.cfg.p_gap = 0;
    run(img, seed, 8, 4, pass("back to back"), first);
    p_sequencer.cfg.gap_min = 1;
    p_sequencer.cfg.gap_max = 200;
    p_sequencer.cfg.p_gap   = 30;
    e = pass("again, with gaps");
    e.same_as = first;
    run(img, seed, 8, 4, e, idx);
    e = pass("another seed");
    e.differs_from = first;
    run(img, seed + 1, 8, 4, e, idx);
  endtask
endclass
