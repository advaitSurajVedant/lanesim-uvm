// L2: 8 steps of 1 to 16 simulated cycles each, on the image of cfg.tiles tiles.
class lanesim_run_vseq extends lanesim_vseq_base;
  `uvm_object_utils(lanesim_run_vseq)
  function new(string name = "lanesim_run_vseq");
    super.new(name);
  endfunction
  task body();
    int idx;
    run(image($sformatf("acc%0d", p_sequencer.cfg.tiles)), seed, 8, 16, pass("8 steps of 1 to 16 cycles"), idx);
  endtask
endclass
