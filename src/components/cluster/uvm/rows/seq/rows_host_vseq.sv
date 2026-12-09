// rows_host_test: every row of every tile written and read back, the tiles taking turns clock by
// clock, before and after 2 runs (so with either value of each tile's bank bit)
class rows_host_vseq extends rows_vseq_base;
  `uvm_object_utils(rows_host_vseq)
  function new(string name = "rows_host_vseq");
    super.new(name);
  endfunction
  task body();
    rows_set s = new();
    s.name = "host";
    foreach (s.progs[k]) begin
      s.progs[k] = new();
      s.progs[k].name    = $sformatf("host.tile%0d", k);
      s.progs[k].n_ff    = 12;
      s.progs[k].ff_base = ROWS - 2 * 12;   // the top 24 rows (1000-1023 at AW = 10) are 12 flip-flop pairs
      s.progs[k].n_in    = 1;
      s.progs[k].words.delete();
      s.progs[k].edge_();
      s.progs[k].make_map();
    end
    load(s);
    repeat (3) begin
      cluster_item wr = make(C_WRITE);
      cluster_item rd = make(C_READ);
      for (int a = 0; a < ROWS; a++)
        for (int nb = 0; nb < 2; nb++) begin
          if (nb == 1 && a < ROWS - 2 * 12) continue;
          foreach (s.progs[k]) begin
            row_t f = fld(a, 1'(nb));
            wr.add_row(k, f, isa_prog::rand_row());
            rd.add_row(k, f);
          end
        end
      send(wr);
      send(rd);
      do_run();
      send(rd);
    end
  endtask
endclass
