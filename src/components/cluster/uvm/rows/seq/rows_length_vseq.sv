// rows_length_test: programs of different lengths on every tile, each tile in turn the one that
// ends last, then all of the same length
class rows_length_vseq extends rows_vseq_base;
  `uvm_object_utils(rows_length_vseq)
  int unsigned n_runs = 2;
  function new(string name = "rows_length_vseq");
    super.new(name);
  endfunction
  task body();
    for (int last = 0; last <= TILES; last++) begin       // last == TILES: all equal
      rows_set     s = new();
      int unsigned top = $urandom_range(30, 110);
      s.name = (last == TILES) ? "equal" : $sformatf("tile%0d_last", last);
      foreach (s.progs[k]) begin
        int unsigned n = (last == TILES || k == last) ? top : $urandom_range(1, top - 5);
        s.progs[k] = new();
        s.progs[k].name = $sformatf("%s.tile%0d", s.name, k);
        if (!s.progs[k].randomize() with { n_slots == n; })
          `uvm_fatal("RAND", "could not randomize a program")
        s.progs[k].build();
      end
      s.random_table($urandom_range(1, 40));
      run_set(s, n_runs);
    end
  endtask
endclass
