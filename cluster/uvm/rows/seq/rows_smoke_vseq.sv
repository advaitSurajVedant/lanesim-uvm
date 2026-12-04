// rows_smoke_test: short random programs and a table of 4 entries, 3 runs
class rows_smoke_vseq extends rows_vseq_base;
  `uvm_object_utils(rows_smoke_vseq)
  function new(string name = "rows_smoke_vseq");
    super.new(name);
  endfunction
  task body();
    rows_set s = new();
    s.name = "smoke";
    foreach (s.progs[k]) begin
      s.progs[k] = new();
      s.progs[k].name = $sformatf("smoke.tile%0d", k);
      if (!s.progs[k].randomize() with { n_slots inside {[4:12]}; ff_base == 48; })
        `uvm_fatal("RAND", "could not randomize a program")
      s.progs[k].build();
    end
    s.random_table(4);
    run_set(s, 3);
  endtask
endclass
