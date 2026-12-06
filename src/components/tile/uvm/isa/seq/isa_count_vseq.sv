// isa_count_test: one short random program, loaded once, run n_runs times back to back with new
// inputs written only before the first run, then every row read back. With n_runs >= 65,536 the
// cycle counter passes 2^16, so its bits 0 to 15 rise and fall. The scoreboard checks error and
// cycles after every run.
class isa_count_vseq extends isa_vseq_base;
  `uvm_object_utils(isa_count_vseq)
  int unsigned n_runs = 65540;
  function new(string name = "isa_count_vseq");
    super.new(name);
  endfunction
  task body();
    isa_prog  p = new();
    row_val_t vals[$];
    p.name = "count";
    if (!p.randomize() with { n_slots == 1; ff_base == 48; })
      `uvm_fatal("RAND", "could not randomize the program knobs")
    p.build();
    load(p);
    foreach (p.in_fields[i]) vals.push_back(isa_prog::rand_row());
    write(p.in_fields, vals);
    repeat (n_runs) run();
    read(p.check_fields);
  endtask
endclass
