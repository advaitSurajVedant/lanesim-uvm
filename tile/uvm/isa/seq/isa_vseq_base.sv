// Base virtual sequence: host operations on the tile (load, write, run, read).
class isa_vseq_base extends uvm_sequence;
  `uvm_object_utils(isa_vseq_base)
  `uvm_declare_p_sequencer(isa_vsqr)

  function new(string name = "isa_vseq_base");
    super.new(name);
  endfunction

  task send(host_item it);
    host_seq s = host_seq::type_id::create("s");
    s.it = it;
    s.start(p_sequencer.sqr);
  endtask

  task load(isa_prog p);
    host_item it = host_item::type_id::create("prog");
    it.kind = H_PROG; it.prog_name = p.name; it.ff_base = AW'(p.ff_base); it.words = p.words;
    p_sequencer.sb.prog_name = p.name;
    send(it);
    write(p.init_fields, p.init_values);
  endtask

  // no_gap: start in the clock right after the previous operation. no_wait (read): do not wait
  // for the answers, so the next operation can follow at once.
  task write(row_t fields[$], row_val_t values[$], bit no_gap = 1'b0);
    host_item it = host_item::type_id::create("write");
    it.kind = H_WRITE; it.fields = fields; it.values = values; it.no_gap = no_gap;
    if (fields.size() > 0) send(it);
  endtask

  task run(bit no_gap = 1'b0);
    host_item it = host_item::type_id::create("run");
    it.kind = H_RUN; it.no_gap = no_gap;
    send(it);
  endtask

  task read(row_t fields[$], bit no_gap = 1'b0, bit no_wait = 1'b0);
    host_item it = host_item::type_id::create("read");
    it.kind = H_READ; it.fields = fields; it.no_gap = no_gap; it.no_wait = no_wait;
    if (fields.size() > 0) send(it);
  endtask

  // Reset the tile: error, bank and cycles go back to 0 (the model follows from the monitor).
  task reset();
    host_item it = host_item::type_id::create("reset");
    it.kind = H_RESET;
    send(it);
  endtask

  // Load a program, then n_runs times: new random inputs, run, read back every row it uses.
  task run_prog(isa_prog p, int unsigned n_runs);
    `uvm_info("PROG", p.summary(), UVM_MEDIUM)
    load(p);
    repeat (n_runs) begin
      row_val_t vals[$];
      foreach (p.in_fields[i]) vals.push_back(isa_prog::rand_row());
      write(p.in_fields, vals);
      run();
      read(p.check_fields);
    end
  endtask

  // A program with reads closer than MIN_DIST sets error, which stays set until reset. So it
  // runs between two resets: its error is seen on its own and the next program starts clean.
  task run_prog_flagged(isa_prog p, int unsigned n_runs);
    bit close = close_reads(p.words) != 0;
    if (close) reset();
    run_prog(p, n_runs);
    if (close) reset();
  endtask
endclass
