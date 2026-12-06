// isa_error_test: what the tile does with programs it should never get
class isa_error_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_error_vseq)
  function new(string name = "isa_error_vseq");
    super.new(name);
  endfunction
  task body();
    isa_prog p;
    instr_t  bad;
    // First, because the error flag is sticky: a LUT that reads source 1 from bank 2. The tile
    // must flag it; its result is undefined, so its row is not compared. The LUTs around it must
    // still work.
    p = small_prog("bank_rule_broken");
    p.lut(16'h6996, in_row(0), in_row(1), in_row(2), in_row(3), comb(0, 0));
    p.lut(16'h6996, in_row(0), in_row(2), in_row(2), in_row(3), comb(3, 7));   // src1 in bank 2
    if (MIN_DIST > 2) p.nop(MIN_DIST - 2);                                      // a legal read
    p.lut(16'haaaa, comb(0, 0), zero(1), zero(2), zero(3), comb(1, 0));
    p.edge_();
    p.make_map();
    foreach (p.check_fields[i])
      if (p.check_fields[i] == comb(3, 7)) begin
        p.check_fields.delete(i);
        break;
      end
    run_prog(p, 1);
    // An unknown opcode in the middle: flagged, run as a NOP, the rest still runs.
    p = small_prog("unknown_opcode");
    p.lut(16'h6996, in_row(0), in_row(1), in_row(2), in_row(3), comb(0, 0));
    bad    = mk_op(OP_NOP);
    bad.op = op_e'(4'h7);
    p.words.push_back(bad);
    if (MIN_DIST > 2) p.nop(MIN_DIST - 2);
    p.lut(16'haaaa, comb(0, 0), zero(1), zero(2), zero(3), ff(0, 1));
    p.edge_();
    p.make_map();
    run_prog(p, 2);
    // No EDGE anywhere in program memory: the tile must stop at the last address, flag the
    // error, and not flip the bank. Every slot is a LUT, so the tail still has to drain.
    p = new();
    p.name  = "no_edge";
    if (!p.randomize() with { ff_base == 48; n_ff == 4; n_in == 4; p_nop == 0; p_hazard == 50; })
      `uvm_fatal("RAND", "could not randomize")
    p.build_no_edge(1024);
    run_prog(p, 1);
  endtask
endclass
