// 65,540 runs of one program, so the cycle counter passes 2^16. +RUNS=n for another count.
class isa_count_test extends isa_base_test;
  `uvm_component_utils(isa_count_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function isa_vseq_base make_vseq();
    isa_count_vseq vs = isa_count_vseq::type_id::create("count");
    int unsigned v;
    if ($value$plusargs("RUNS=%d", v)) vs.n_runs = v;
    return vs;
  endfunction
endclass
