// isa_port_test: the row port at the edges of a run, where its registers meet the run's start
// and the flip of `bank`. Each flip-flop's current row is written in the clock before start and
// read in the first clock after busy falls; the run reads it, so a write translated with the
// wrong `bank` gives a wrong result. Then the other way round: reads in the clock before start,
// a write in the first clock after busy falls, and a read of that row in the next clock.
class isa_port_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_port_vseq)
  int unsigned n_rounds = 6;            // even and odd: both values of `bank` at every edge
  function new(string name = "isa_port_vseq");
    super.new(name);
  endfunction

  task body();
    isa_prog  p = small_prog("port_edges");
    row_t     cur[$], ins[$], all[$];
    row_val_t v[$];

    // For each memory bank b: copy flip-flop b's current value into a comb row, and give it the
    // next value (its current value) ^ (an input of the next memory bank).
    for (int b = 0; b < 4; b++) begin
      int   c = (b + 1) % 4;
      row_t s [4];
      for (int k = 0; k < 4; k++) s[k] = zero(k);
      s[b] = ff(b);
      p.lut(tt_xor(b, b), s[0], s[1], s[2], s[3], comb(b, 0));
      s[c] = in_row(c);
      p.lut(tt_xor(b, c), s[0], s[1], s[2], s[3], ff(b, 1'b1));
      cur.push_back(ff(b));
      ins.push_back(in_row(c));
    end
    p.edge_();
    p.make_map();
    all = p.check_fields;
    load(p);

    for (int unsigned r = 0; r < n_rounds; r++) begin
      // A write in the clock before start; a read in the first clock after busy falls.
      v.delete();
      foreach (cur[i]) v.push_back(isa_prog::rand_row());
      foreach (ins[i]) v.push_back(isa_prog::rand_row());
      write({cur, ins}, v);
      run(1'b1);
      read(all, 1'b1);

      // Reads in the clock before start; a write in the first clock after busy falls, and a read
      // of the same row in the next clock.
      v.delete();
      foreach (ins[i]) v.push_back(isa_prog::rand_row());
      write(ins, v);
      read(all, 1'b0, 1'b1);
      run(1'b1);
      v.delete();
      v.push_back(isa_prog::rand_row());
      write({cur[r % 4]}, v, 1'b1);
      read({cur[r % 4]}, 1'b1);
      read(all);
    end
  endtask
endclass
