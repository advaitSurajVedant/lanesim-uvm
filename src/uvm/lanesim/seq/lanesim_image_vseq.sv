// L4 and L5: images the firmware must refuse. (a) Bit 0 of tile 0's first instruction word
// flipped, the sum left: code 1, detail 8. (b) The 3-tile image on 2 tiles: the LOADs and WRITEs
// to tile 2 are errors, so the first RUN comes back with error = 1: code 3, step 1. (c) The
// good image after both: pass.
class lanesim_image_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_image_vseq)
  function new(string name = "lanesim_image_vseq");
    super.new(name);
  endfunction
  task body();
    lanesim_image good = image($sformatf("acc%0d", p_sequencer.cfg.tiles));
    int           idx;
    run(good.flipped(3, 0), seed, 8, 1, fail("one bit flipped", 1, 8), idx);
    if (p_sequencer.cfg.tiles < 3)
      run(image("acc3"), seed, 8, 1, fail("3-tile image", 3, 1), idx);
    run(good, seed, 8, 1, pass("the good image after"), idx);
  endtask
endclass
