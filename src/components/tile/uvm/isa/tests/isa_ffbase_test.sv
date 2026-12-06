// cfg_ff_base over its whole legal range: 33 random programs whose ff_base walks ff_base[9:5]
// through 0 to 31 and ff_base[4:0] through every even value (isa_random_vseq, ff_walk), 2 runs
// each. The scoreboard checks every row read back against the model.
class isa_ffbase_test extends isa_base_test;
  `uvm_component_utils(isa_ffbase_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function isa_vseq_base make_vseq();
    isa_random_vseq vs = isa_random_vseq::type_id::create("ffbase");
    vs.n_progs = 33;
    vs.n_runs  = 2;
    vs.ff_walk = 1'b1;
    return vs;
  endfunction
endclass
