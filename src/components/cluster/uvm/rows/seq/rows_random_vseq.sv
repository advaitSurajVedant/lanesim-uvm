// rows_random_test: random programs on every tile and a random table of 0 to 200 entries. Every
// other set starts each run in the clock after its last input write. The odd sets take their
// first flip-flop rows anywhere in the legal range, bits 2:0 stepping 0, 2, 4, 6 set by set, so
// bits 1 and 2 of every tile's cfg_ff_base rise and fall. Every set loads a program word of all
// ones and one of all zeros first (fill_prog).
class rows_random_vseq extends rows_vseq_base;
  `uvm_object_utils(rows_random_vseq)
  int unsigned n_sets = 20;
  int unsigned n_runs = 3;
  function new(string name = "rows_random_vseq");
    super.new(name);
  endfunction
  task body();
    for (int unsigned n = 0; n < n_sets; n++) begin
      rows_set s = new();
      s.name = $sformatf("%s.set%0d", get_name(), n);
      s.random_progs(0, n % 2 ? 2 * ((n / 2) % 4) : -1);
      s.random_table($urandom_range(0, 9) == 0 ? 0 : $urandom_range(1, 200));
      back_to_back = n % 2;           // every other set starts its runs right after the inputs
      fill_prog    = 1'b1;
      run_set(s, n_runs);
    end
  endtask
endclass
