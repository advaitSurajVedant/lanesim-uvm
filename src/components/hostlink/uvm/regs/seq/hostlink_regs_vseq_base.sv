// Base virtual sequence of the register front-end level: the program a CPU would run. It extends
// the link level's base sequence, so random traffic, clocks and resets are the same, but a command
// goes through the bus in the registers' form: stores to CMD0, CMD1, CMD2 where needed, then
// CMD3. With p_above percent, each of tile, addr and data also carries bits above what the
// machine uses, which hostlink_regs must drop. The program counts the
// results it is owed (one per READ and per RUN) and reads one, RSP0 then RSP1, before it sends a
// READ or RUN while `unread_max` are unread. At most 24 (the deadlock limit in src/components/hostlink/README.md).
// A reset flushes what it was owed.
class hostlink_regs_vseq_base extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_regs_vseq_base)

  int unsigned unread_max = 8;
  int unsigned unread = 0, unread_epoch = 0;
  bit          all_stores = 1'b0;            // store CMD0 to CMD2 for every command that needs them
  int unsigned p_above    = 25;              // percent: a field carries bits above the used ones
  int unsigned results_read = 0;

  function new(string name = "hostlink_regs_vseq_base");
    super.new(name);
  endfunction

  function hostlink_regs_vsqr rv();
    hostlink_regs_vsqr r;
    if (!$cast(r, m_sequencer)) `uvm_fatal("VSQR", "not on a hostlink_regs_vsqr")
    return r;
  endfunction

  function hostlink_regs_cfg rcfg();
    return rv().rcfg;
  endfunction

  // results owed, after any reset since the last look
  function int unsigned owed();
    if (unread_epoch != rcfg().resets) begin
      unread       = 0;
      unread_epoch = rcfg().resets;
    end
    return unread;
  endfunction

  task job(hostlink_bus_item it);
    hostlink_bus_seq s = hostlink_bus_seq::type_id::create("s");
    s.it = it;
    s.start(rv().bus_sqr);
    it.rdata = s.it.rdata; it.result = s.it.result; it.waits = s.it.waits;
    it.transfers = s.it.transfers; it.aborted = s.it.aborted; it.epoch = s.it.epoch;
  endtask

  // c in the registers' form; with p_above percent per field, random bits above the used ones in
  // the tile, the addr (above LADDR_W in 17:0 for a LOAD, above ROWF_W in 19:0 otherwise) and the
  // data (above DATA_W).
  function regs_cmd_t regs_form(cmd_t c);
    regs_cmd_t f = to_regs(c);
    if ($urandom_range(99) < p_above)
      f.tile |= C3_TILE_W'($urandom_range((1 << (C3_TILE_W - TILE_W)) - 1, 1)) << TILE_W;
    if ($urandom_range(99) < p_above) begin
      if (c.op == CMD_LOAD) f.addr |= C3_TILE'($urandom_range((1 << (C3_KIND - LADDR_W)) - 1, 1)) << LADDR_W;
      else                  f.addr |= C3_TILE'($urandom_range((1 << (C3_TILE - ROWF_W)) - 1, 1)) << ROWF_W;
    end
    if ($urandom_range(99) < p_above)
      f.data |= C_DATA_W'($urandom_range((1 << (C_DATA_W - DATA_W)) - 1, 1)) << DATA_W;
    return f;
  endfunction

  // A command through the bus. Before a READ or a RUN, read results while unread_max are owed.
  virtual task send(cmd_t c, int unsigned gap = 0);
    hostlink_bus_item it = hostlink_bus_item::type_id::create("it");
    bit gives = c.op == CMD_READ || c.op == CMD_RUN;
    int unsigned limit = unread_max > 24 ? 24 : unread_max;
    logic [63:0] r;
    if (gives) while (owed() >= limit && limit > 0) read_result(r);
    it.job        = BUS_CMD;
    it.c          = c;
    it.f          = regs_form(c);
    it.gap        = gap;
    it.all_stores = all_stores;
    job(it);
    void'(owed());
    if (gives && !it.aborted && it.epoch == rcfg().resets) unread++;
  endtask

  // One result: RSP0 then RSP1 (or RSP1 only). Returns it; 'x if a reset cut the read.
  task automatic read_result(output logic [63:0] r, input bit rsp1_only = 1'b0);
    hostlink_bus_item it = hostlink_bus_item::type_id::create("it");
    it.job       = BUS_RESULT;
    it.rsp1_only = rsp1_only;
    job(it);
    r = 'x;
    void'(owed());
    if (!it.aborted) begin
      r = it.result;
      results_read++;
      if (unread > 0 && it.epoch == rcfg().resets) unread--;
    end
  endtask

  // One transfer as given. Returns bus_rdata; sets `waits` to the clocks it waited.
  task automatic access(logic [31:0] addr, logic [3:0] wstrb, logic [31:0] wdata,
                        output logic [31:0] rdata, output int unsigned waits);
    hostlink_bus_item it = hostlink_bus_item::type_id::create("it");
    it.job   = BUS_ACCESS;
    it.addr  = addr;
    it.wstrb = wstrb;
    it.wdata = wdata;
    job(it);
    rdata = it.rdata;
    waits = it.waits;
  endtask

  task automatic status(output logic [1:0] s);
    logic [31:0] r;
    int unsigned w;
    access(reg_addr(R_STATUS), 4'b0000, '0, r, w);
    s = r[1:0];
  endtask

  // Before the test's own traffic: a RUN of 1 and its result, read only once STATUS says it is
  // there, so no transfer waits. A test whose program hangs later on a broken design (a result
  // that never comes) has still checked a RUN result when the watchdog ends it.
  task pre_body();
    logic [1:0]  s;
    logic [63:0] r;
    send(make_run(1));
    for (int i = 0; i < 10000; i++) begin
      status(s);
      if (s[0]) break;
    end
    if (s[0]) read_result(r);
  endtask

  // Read every result owed, then wait until all is checked.
  virtual task drain();
    logic [63:0] r;
    while (owed() > 0) read_result(r);
    super.drain();
  endtask

  task body();
    traffic(n_cmds);
    drain();
  endtask
endclass
