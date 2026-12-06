// isa_smoke_test
class isa_smoke_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_smoke_vseq)
  function new(string name = "isa_smoke_vseq");
    super.new(name);
  endfunction
  task body();
    isa_prog p = small_prog("smoke");
    // a = in0 ^ in1; b = a & in3; next ff50 = b | ff50; then EDGE. Each read MIN_DIST slots
    // after its write.
    p.lut(tt_xor(0, 1), in_row(0), in_row(1), zero(2), zero(3), comb(0, 0));
    p.nop(MIN_DIST - 1);
    p.lut(16'h8888,     comb(0, 0), in_row(1, 1), zero(2), zero(3), comb(0, 1));  // and of src0, src1
    p.nop(MIN_DIST - 1);
    p.lut(16'heeee,     comb(0, 1), ff(1), zero(2), zero(3), ff(1, 1));         // or of src0, src1
    p.edge_();
    p.make_map();
    run_prog(p, 3);
  endtask
endclass
