// Everything in one simulation, so the coverage sees all of it: every bit of the boundary both
// ways, the four clock ratios, RUN counts, the neighbouring commands, the slow host, resets, the
// error path, a tile's error on every tile, and one RUN of 2 ** (CYCLES_BITS - 1) cycles followed
// by a reset, so the counted bits of cycles rise and fall. long_n (+LONG_RUN=n in the test) makes
// that RUN longer: make coverage gives 32,768 on acc2, so bits 0 to 15 of cycles rise and fall.
class system_closure_vseq extends system_vseq_base;
  `uvm_object_utils(system_closure_vseq)
  int unsigned long_n = 1 << (system_coverage::CYCLES_BITS - 1);

  function new(string name = "system_closure_vseq");
    super.new(name);
  endfunction

  task body();
    system_ratio_vseq     ratio = system_ratio_vseq::type_id::create("ratio");
    system_run_vseq       runs  = system_run_vseq::type_id::create("runs");
    system_neighbour_vseq nb    = system_neighbour_vseq::type_id::create("nb");
    system_slow_host_vseq slow  = system_slow_host_vseq::type_id::create("slow");
    system_reset_vseq     rst   = system_reset_vseq::type_id::create("rst");
    system_error_vseq     err   = system_error_vseq::type_id::create("err");
    system_tile_error_vseq terr = system_tile_error_vseq::type_id::create("terr");
    chunk(10);
    toggle_sweep();
    ratio.n_cycles = 40;  ratio.start(m_sequencer, this);
    runs.n_cycles  = 30;  runs.start(m_sequencer, this);
    nb.n_cycles    = 40;  nb.start(m_sequencer, this);
    slow.n_cycles  = 40;  slow.start(m_sequencer, this);
    rst.n_each     = 1;   rst.n_cycles = 40;  rst.start(m_sequencer, this);
    err.n_each     = 1;   err.n_cycles = 20;  err.start(m_sequencer, this);
    terr.one_cause = 1'b1; terr.n_cycles = 20; terr.start(m_sequencer, this);
    long_run(long_n);
    reset_and_reload(RST_IDLE);
    toggle_sweep();
    chunk(10);
  endtask

  // Every bit of the load port, the row port's data and address, both ways, on rows and table
  // entries the design does not use: the last two table entries, 2^LADDR_W - 1 and - 2 (1023 and
  // 1022 at AW = 10; the table length stays), and the last scratch row, 2^ROW_AW - 1, with nb = 1.
  task toggle_sweep();
    cmd_t c [$];
    c.push_back(make_load(LOAD_XCHG, (1 << TILE_W) - 1, (1 << LADDR_W) - 1, '1));
    c.push_back(make_load(LOAD_XCHG, 0, (1 << LADDR_W) - 2, '0));
    c.push_back(make(CMD_WRITE, 0, scratch_field(1, (1 << ROW_AW) - 1), '1));
    c.push_back(make(CMD_READ,  0, scratch_field(1, (1 << ROW_AW) - 1), '0));
    c.push_back(make(CMD_WRITE, 0, scratch_field(1, (1 << ROW_AW) - 1), '0));
    c.push_back(make(CMD_READ,  0, scratch_field(1, (1 << ROW_AW) - 1), '0));
    cmds(c);
  endtask

  // One RUN of n cycles with each lane's next inputs held, compared after the n-th.
  task long_run(int unsigned n);
    system_cycle_item it = item(SYS_CYCLE);
    foreach (it.in_vec[i]) it.in_vec[i] = p_sequencer.stims[i].next(1);
    it.n_run = n;
    send_item(it);
  endtask
endclass
