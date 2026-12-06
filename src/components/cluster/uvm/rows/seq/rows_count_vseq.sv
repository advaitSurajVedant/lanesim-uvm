// rows_count_test: n_runs runs back to back of one set (programs of one instruction, no table),
// then every row read back. With n_runs >= 65,536 the cluster's cycles count passes 2^16, so bits
// 0 to 15 of cycles rise and fall. The scoreboard checks every run's done and cycles.
class rows_count_vseq extends rows_vseq_base;
  `uvm_object_utils(rows_count_vseq)
  int unsigned n_runs = 65540;
  function new(string name = "rows_count_vseq");
    super.new(name);
  endfunction
  task body();
    rows_set s = new();
    s.name = "count";
    foreach (s.progs[k]) begin
      s.progs[k] = new();
      s.progs[k].name = $sformatf("count.tile%0d", k);
      if (!s.progs[k].randomize() with { n_slots == 1; })
        `uvm_fatal("RAND", "could not randomize a program")
      s.progs[k].build();
    end
    load(s);
    write_inputs(s);
    repeat (n_runs) do_run();
    read_back(s);
  endtask
endclass
