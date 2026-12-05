// rows_stall_test: tables that turn round between two tiles every 1 to XCHG_LAG + 1 entries
class rows_stall_vseq extends rows_vseq_base;
  `uvm_object_utils(rows_stall_vseq)
  int unsigned n_sets = 6;
  function new(string name = "rows_stall_vseq");
    super.new(name);
  endfunction
  task body();
    for (int unsigned n = 0; n < n_sets; n++) begin
      rows_set s = new();
      int      a = n % TILES, b = (n + 1) % TILES;
      s.name = $sformatf("stall%0d", n);
      s.random_progs();
      s.alternating_table($urandom_range(20, 120), a, b);
      run_set(s, 2);
    end
  endtask
endclass
