// rows_xchg_test: tables of 0 entries, 1, 300, 700 (bit 9 of the length) and the full table of
// XCHG_DEPTH entries
class rows_xchg_vseq extends rows_vseq_base;
  `uvm_object_utils(rows_xchg_vseq)
  function new(string name = "rows_xchg_vseq");
    super.new(name);
  endfunction
  task body();
    int unsigned lens [5] = '{0, 1, 300, 700, XCHG_DEPTH};
    foreach (lens[i]) begin
      rows_set s = new();
      s.name = $sformatf("table%0d", lens[i]);
      s.random_progs(lens[i] >= 512 ? ROWS - 24 : lens[i] >= 64 ? 200 : 0);   // ROWS - 24: 1,000 at AW = 10
      s.random_table(lens[i]);
      if (s.entries.size() != lens[i])
        `uvm_fatal("TABLE", $sformatf("only %0d of %0d table entries fit the rows", s.entries.size(), lens[i]))
      run_set(s, 2);
    end
  endtask
endclass
