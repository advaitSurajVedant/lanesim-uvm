// rows_random_test: random programs on every tile and a random table of 0 to 200 entries. Every
// other set starts each run in the clock after its last input write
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
      s.random_progs();
      s.random_table($urandom_range(0, 9) == 0 ? 0 : $urandom_range(1, 200));
      back_to_back = n % 2;           // every other set starts its runs right after the inputs
      run_set(s, n_runs);
    end
  endtask
endclass
