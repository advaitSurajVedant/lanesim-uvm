// Random programs, with the knobs constrained by the test.
// ff_walk: program n has ff_base 32 n + (2 n + 16) mod 32 for n < 32, so ff_base[9:5] takes every
// value from 0 to 31 in turn and ff_base[4:0] every even value, twice; from n = 32 on, 48. Every
// entry of the tile's compare tables then rises and falls (isa_ffbase_test).
class isa_random_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_random_vseq)
  int unsigned n_progs  = 50;
  int unsigned n_runs   = 4;
  int unsigned min_hazard = 0;            // raise to make reads of recent results more likely
  int unsigned max_nop    = 30;
  int unsigned min_ff_dst = 0;
  bit          ff_walk    = 1'b0;

  function new(string name = "isa_random_vseq");
    super.new(name);
  endfunction

  task body();
    for (int unsigned n = 0; n < n_progs; n++) begin
      isa_prog p = new();
      p.name = $sformatf("%s.prog%0d", get_name(), n);
      if (ff_walk) p.ff_set = n < (1 << (AW - 5)) ? 32 * n + (2 * n + 16) % 32 : 48;
      if (!p.randomize() with { p_hazard >= min_hazard; p_nop <= max_nop;
                                p_ff_dst >= min_ff_dst; })
        `uvm_fatal("RAND", "could not randomize the program knobs")
      p.build();
      run_prog(p, n_runs);
    end
  endtask
endclass
