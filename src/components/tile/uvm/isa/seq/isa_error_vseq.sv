// isa_error_test: what the tile does with programs it should never get, and a program after them
class isa_error_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_error_vseq)
  function new(string name = "isa_error_vseq");
    super.new(name);
  endfunction
  task body();
    isa_prog p;
    instr_t  bad;
    // First, because the error flag is sticky: 4 LUTs, each with one source outside its bank,
    // source k in bank 3 - k, so every bank bit of every source slot rises and falls. The tile
    // must flag them; their results are undefined, so their rows are not compared. The LUTs
    // around them must still work.
    p = small_prog("bank_rule_broken");
    p.lut(16'h6996, in_row(0), in_row(1), in_row(2), in_row(3), comb(0, 0));
    for (int k = 0; k < 4; k++) begin
      row_t s [4];
      ins(s);
      s[k] = in_row(3 - k);                                                    // src k in bank 3 - k
      p.lut(16'h6996, s[0], s[1], s[2], s[3], comb(3, 4 + k));
    end
    if (MIN_DIST > 2) p.nop(MIN_DIST - 2);                                      // a legal read
    p.lut(16'haaaa, comb(0, 0), zero(1), zero(2), zero(3), comb(1, 0));
    p.edge_();
    p.make_map();
    for (int k = 0; k < 4; k++)
      foreach (p.check_fields[i])
        if (p.check_fields[i] == comb(3, 4 + k)) begin
          p.check_fields.delete(i);
          break;
        end
    run_prog(p, 1);
    // Unknown opcodes 7 to 15 in the middle: flagged, run as NOPs, the rest still runs.
    p = small_prog("unknown_opcode");
    p.lut(16'h6996, in_row(0), in_row(1), in_row(2), in_row(3), comb(0, 0));
    for (int o = 7; o <= 15; o++) begin
      bad    = mk_op(OP_NOP);
      bad.op = op_e'(4'(o));
      p.words.push_back(bad);
    end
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
    p.build_no_edge(PROG_DEPTH);
    run_prog(p, 1);
    // A program after it: loaded from address 0 again, it runs from address 0 again.
    p = small_prog("after_no_edge");
    p.lut(16'h6996, in_row(0), in_row(1), in_row(2), in_row(3), comb(0, 0));
    p.edge_();
    p.make_map();
    run_prog(p, 1);
  endtask
endclass
