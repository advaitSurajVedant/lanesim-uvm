// Random programs, with the knobs constrained by the test.
// ff_walk: the two halves of the tile's compare (tile_pkg: CMP_HI_W high bits, CMP_LO_W low bits,
// 5 and 5 at AW = 10). Program n < 2^CMP_HI_W has ff_base n in the high half and
// (2 n + 2^(CMP_LO_W - 1)) mod 2^CMP_LO_W in the low half, so the high half takes every value in
// turn and the low half every even value (at least once); from n = 2^CMP_HI_W on, 48. At AW = 10
// that is 32 n + (2 n + 16) mod 32 for n < 32. Every entry of the tile's compare tables then rises
// and falls (isa_ffbase_test). FF_WALK_PROGS programs walk both halves and run one more.
class isa_random_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_random_vseq)
  int unsigned n_progs  = 50;
  int unsigned n_runs   = 4;
  int unsigned min_hazard = 0;            // raise to make reads of recent results more likely
  int unsigned max_nop    = 30;
  int unsigned min_ff_dst = 0;
  bit          ff_walk    = 1'b0;

  static function int unsigned ff_walk_base(int unsigned n);
    if (n >= (1 << CMP_HI_W)) return 48;
    return (n << CMP_LO_W) + (2 * n + (1 << (CMP_LO_W - 1))) % (1 << CMP_LO_W);
  endfunction

  function new(string name = "isa_random_vseq");
    super.new(name);
  endfunction

  task body();
    for (int unsigned n = 0; n < n_progs; n++) begin
      isa_prog p = new();
      p.name = $sformatf("%s.prog%0d", get_name(), n);
      if (ff_walk) p.ff_set = ff_walk_base(n);
      if (!p.randomize() with { p_hazard >= min_hazard; p_nop <= max_nop;
                                p_ff_dst >= min_ff_dst; })
        `uvm_fatal("RAND", "could not randomize the program knobs")
      p.build();
      run_prog(p, n_runs);
    end
  endtask
endclass
