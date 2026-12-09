// The top address bits at every AW: the host on every row with the first flip-flop row in the
// upper half and in the middle of both compare halves, then a program longer than half the
// program memory on the top rows (isa_top_vseq). The scoreboard checks every row read back.
class isa_top_test extends isa_base_test;
  `uvm_component_utils(isa_top_test)
  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction
  function isa_vseq_base make_vseq();
    return isa_top_vseq::type_id::create("top");
  endfunction
endclass
