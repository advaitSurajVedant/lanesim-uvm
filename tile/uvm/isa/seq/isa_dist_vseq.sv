// isa_dist_test: random programs with reads closer than MIN_DIST planted in them
class isa_dist_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_dist_vseq)
  int unsigned n_progs = 60;
  int unsigned n_runs  = 2;
  int unsigned p_close = 25;              // % of sources that read a result too soon

  function new(string name = "isa_dist_vseq");
    super.new(name);
  endfunction

  // Each program has at least one read 1 to MIN_DIST - 1 slots after its write (none exist
  // when MIN_DIST = 1). The tile must set error, which the model predicts; the run still ends
  // with done. A reset before and after each program shows each one's error on its own.
  task body();
    for (int unsigned n = 0; n < n_progs; n++) begin
      isa_prog p = new();
      p.name    = $sformatf("%s.prog%0d", get_name(), n);
      p.p_close = p_close;
      repeat (20) begin
        if (!p.randomize() with { n_slots >= 9; p_hazard >= 30; p_nop <= 10; })
          `uvm_fatal("RAND", "could not randomize the program knobs")
        p.build();
        if (MIN_DIST == 1 || close_reads(p.words) != 0) break;
      end
      if (MIN_DIST > 1 && close_reads(p.words) == 0)
        `uvm_fatal("DIST", $sformatf("%s: no read closer than MIN_DIST = %0d in 20 tries", p.name, MIN_DIST))
      `uvm_info("DIST", $sformatf("%s: %0d reads closer than MIN_DIST = %0d", p.name,
                                  close_reads(p.words), MIN_DIST), UVM_MEDIUM)
      run_prog_flagged(p, n_runs);
    end
  endtask
endclass
