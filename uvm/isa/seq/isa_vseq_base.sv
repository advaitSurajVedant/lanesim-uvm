// Base virtual sequence: every operation goes to both tiles at the same time.
class isa_vseq_base extends uvm_sequence;
  `uvm_object_utils(isa_vseq_base)
  `uvm_declare_p_sequencer(isa_vsqr)

  function new(string name = "isa_vseq_base");
    super.new(name);
  endfunction

  task both(host_item it);
    host_seq s0 = host_seq::type_id::create("s0");
    host_seq s2 = host_seq::type_id::create("s2");
    s0.it = it;
    s2.it = it;
    fork
      s0.start(p_sequencer.sqr_v0);
      s2.start(p_sequencer.sqr_v1);
    join
  endtask

  task load(isa_prog p);
    host_item it = host_item::type_id::create("prog");
    it.kind = H_PROG; it.prog_name = p.name; it.ff_base = AW'(p.ff_base); it.words = p.words;
    p_sequencer.sb.prog_name = p.name;
    both(it);
    write(p.init_fields, p.init_values);
  endtask

  task write(row_t fields[$], row_val_t values[$]);
    host_item it = host_item::type_id::create("write");
    it.kind = H_WRITE; it.fields = fields; it.values = values;
    if (fields.size() > 0) both(it);
  endtask

  task run();
    host_item it = host_item::type_id::create("run");
    it.kind = H_RUN;
    both(it);
  endtask

  task read(row_t fields[$]);
    host_item it = host_item::type_id::create("read");
    it.kind = H_READ; it.fields = fields;
    if (fields.size() > 0) both(it);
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
endclass
