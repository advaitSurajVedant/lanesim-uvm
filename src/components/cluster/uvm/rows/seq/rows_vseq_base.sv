// Base virtual sequence: host operations on the cluster (load, write, run, read, reset).
class rows_vseq_base extends uvm_sequence;
  `uvm_object_utils(rows_vseq_base)
  `uvm_declare_p_sequencer(rows_vsqr)

  function new(string name = "rows_vseq_base");
    super.new(name);
  endfunction

  task send(cluster_item it);
    item_seq s = item_seq::type_id::create("s");
    s.it = it;
    s.start(p_sequencer.sqr);
  endtask

  function cluster_item make(item_kind_e kind);
    cluster_item it = cluster_item::type_id::create("it");
    it.kind = kind;
    return it;
  endfunction

  task do_run();    send(make(C_RUN));    endtask
  task do_reset();  send(make(C_RESET));  endtask

  // An entry's fields with every bit above the RW and TW bits the cluster uses set: the cluster
  // must ignore them.
  function xchg_load_t ones_above(xchg_load_t f);
    f.src_tile |= ~XL_TILE_W'((1 << TW) - 1);
    f.src_row  |= ~XL_ROW_W'((1 << RW) - 1);
    f.dst_tile |= ~XL_TILE_W'((1 << TW) - 1);
    f.dst_row  |= ~XL_ROW_W'((1 << RW) - 1);
    return f;
  endfunction

  // Every program, every first flip-flop row, the table and its length, through the load port.
  // Every entry at an odd table address carries ones in every bit above the used ones.
  // With fill_prog, each tile first gets a program word of all ones and then one of all zeros at
  // address 0, which its program then overwrites: every bit of the load word rises and falls.
  bit fill_prog = 0;
  task load(rows_set s);
    cluster_item it = make(C_LOAD);
    p_sequencer.sb.set_name = s.name;
    foreach (s.progs[k]) begin
      if (fill_prog) begin
        it.add_load(LOAD_PROG, k, 0, '1);
        it.add_load(LOAD_PROG, k, 0, '0);
      end
      foreach (s.progs[k].words[i]) it.add_load(LOAD_PROG, k, i, LW'(s.progs[k].words[i]));
      it.add_load(LOAD_FF_BASE, k, 0, LW'(s.progs[k].ff_base));
    end
    foreach (s.entries[i]) begin
      xchg_load_t f = xchg_fields(s.entries[i]);
      if (i % 2) f = ones_above(f);
      it.add_entry(i, f);
    end
    it.add_load(LOAD_XCHG_LEN, 0, 0, LW'(s.entries.size()));
    send(it);
    it = make(C_WRITE);
    foreach (s.progs[k])
      foreach (s.progs[k].init_fields[i])
        it.add_row(k, s.progs[k].init_fields[i], s.progs[k].init_values[i]);
    send(it);
  endtask

  // New random inputs. With then_run, the run starts in the clock after the last write, as the
  // tile allows (c_tile_access_before_start in cluster_sva).
  task write_inputs(rows_set s, bit then_run = 0);
    cluster_item it = make(C_WRITE);
    foreach (s.progs[k])
      foreach (s.progs[k].in_fields[i]) it.add_row(k, s.progs[k].in_fields[i], isa_prog::rand_row());
    it.then_run = then_run;
    if (it.fields.size() > 0) send(it);
    else if (then_run)        do_run();
  endtask

  task read_back(rows_set s);
    cluster_item it = make(C_READ);
    foreach (s.progs[k])
      foreach (s.progs[k].check_fields[i]) it.add_row(k, s.progs[k].check_fields[i]);
    send(it);
  endtask

  // Load a set, then n_runs times: new random inputs, run, read back every row of every tile.
  // back_to_back: each run starts in the clock after the last input write.
  bit back_to_back = 0;
  task run_set(rows_set s, int unsigned n_runs);
    `uvm_info("SET", s.summary(), UVM_MEDIUM)
    load(s);
    repeat (n_runs) begin
      write_inputs(s, back_to_back);
      if (!back_to_back) do_run();
      read_back(s);
    end
  endtask
endclass
