// rows_missing_test: reads of tiles at or above TILES, between reads of real tiles clock by
// clock, after every run. Each is answered HOST_RD_LAT clocks later with 0, like a real read, and
// error goes up. Writes to such tiles are ignored.
class rows_missing_vseq extends rows_vseq_base;
  `uvm_object_utils(rows_missing_vseq)
  int unsigned n_runs = 3;
  function new(string name = "rows_missing_vseq");
    super.new(name);
  endfunction
  task body();
    rows_set s = new();
    int      n_missing = MAX_TILES - TILES;
    s.name = "missing_tile";
    s.random_progs();
    s.random_table(20);
    do_reset();
    load(s);
    repeat (n_runs) begin
      cluster_item wr = make(C_WRITE);
      cluster_item rd = make(C_READ);
      write_inputs(s);
      do_run();
      foreach (s.progs[k])
        foreach (s.progs[k].check_fields[i]) begin
          row_t f = s.progs[k].check_fields[i];
          rd.add_row(k, f);
          if (n_missing > 0 && i % 2 == 0) begin
            rd.add_row(TILES + i % n_missing, f);
            wr.add_row(TILES + i % n_missing, f, isa_prog::rand_row());
          end
        end
      send(rd);
      if (wr.fields.size() > 0) send(wr);
    end
    do_reset();
  endtask
endclass
