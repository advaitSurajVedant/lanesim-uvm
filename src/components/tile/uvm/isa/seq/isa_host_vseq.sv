// isa_host_test: the host port and the bank rule, without running much. The top 2 n_ff rows are
// flip-flop pairs (n_ff = 12 in isa_host_test; isa_top_vseq sets more).
class isa_host_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_host_vseq)
  int unsigned n_ff = 12;
  function new(string name = "isa_host_vseq");
    super.new(name);
  endfunction
  task body();
    isa_prog  p = small_prog("host_all_rows");
    row_t     f[$];
    row_val_t v[$];
    p.n_ff    = n_ff;
    p.ff_base = ROWS - 2 * p.n_ff;        // 12 pairs: the top 24 rows (1000..1023 at AW = 10)
    p.edge_();
    p.make_map();
    load(p);
    for (int a = 0; a < ROWS; a++) begin  // every row: comb rows once, pairs on both banks
      f.push_back(fld(a, 1'b0));
      v.push_back(isa_prog::rand_row());
      if (a >= p.ff_base && a[0] == 1'b0) begin
        f.push_back(fld(a, 1'b1));
        v.push_back(isa_prog::rand_row());
      end
    end
    write(f, v);
    read(f);
    run();                                // EDGE only: the pairs swap roles
    read(f);
    run();
    read(f);
  endtask
endclass
