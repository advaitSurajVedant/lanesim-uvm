// Tile responder: plays TILES tiles on the cluster's tile side, as tile/README.md specifies a
// tile's ports, timing and errors. It is written from that page alone and knows nothing about
// the cluster's RTL. Each tile's program and rows are an isa_model (the model the tile itself is
// checked against, compiled in from tile/uvm/isa/env/isa_model.sv), one per tile, separate from
// the scoreboard's. Clock edge e is the edge that samples the inputs of clock e.
//
//   tile_prog_we   stores tile_prog_wdata at tile_prog_addr in that tile's program
//   tile_row_we    the row lands in the tile's memory at edge e + 2. Its physical row comes from
//                  the row field, the first flip-flop row of clock e, and the bank at e + 2
//   tile_row_re    the row is taken from memory at edge e + 2, the same way, and is on
//                  tile_row_rdata for the edge e + ROW_RD_LAT (4). In every other clock
//                  tile_row_rdata is random, so a row taken in the wrong clock is wrong
//   tile_start     every tile runs its program from address 0 with its first flip-flop row of
//                  clock e (isa_model::run, N instructions, EDGE included), after the writes of
//                  clocks e - 1 and e have landed. The tile is busy for clocks e + 1 to
//                  e + N + 9; tile_done is high in clock e + N + 10 only, and tile_error then
//                  shows the run's error (sticky, as the tile's). The bank flips with the run
//   rst_n low      clears busy, done, error, the bank, the cycle count and the accesses in
//                  flight; the programs and the rows stay (they are memories)
//
// It reports a rule break, as tile_sva does on a real tile, when a tile is written, read or
// loaded while busy (the access is ignored, as the tile ignores it), gets tile_start while busy
// (ignored), gets a row write and a row read in one clock, or sees its first flip-flop row change
// from the clock before tile_start to the last busy clock.
class cluster_tile_responder extends uvm_component;
  `uvm_component_utils(cluster_tile_responder)
  cluster_agent_cfg               cfg;
  virtual cluster_tile_if #(TILES) v;

  typedef struct {
    longint unsigned at;            // the edge at which the access reaches the memory
    row_t            field;
    logic [AW-1:0]   ff_base;       // the first flip-flop row in the clock of the access
    row_val_t        value;         // for a write
  } access_t;

  isa_model        m [TILES];
  access_t         writes [TILES][$];
  access_t         reads  [TILES][$];
  access_t         answers [TILES][$];      // rows taken from memory, to drive at edge .at
  bit              started [TILES];         // tile_start taken, the run not executed yet
  bit              running [TILES];         // busy, or done not yet driven
  longint unsigned start_at [TILES];
  longint unsigned done_at [TILES];         // the edge that sees tile_done
  logic [AW-1:0]   ff_run [TILES];
  logic [AW-1:0]   ff_prev [TILES];
  longint unsigned clocks = 0;
  int unsigned     n_starts = 0, n_writes = 0, n_reads = 0, n_prog = 0, rule_breaks = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    foreach (m[k]) m[k] = new();
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(cluster_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cluster_agent_cfg not set")
    v = cfg.tvif;
    if (v == null) `uvm_fatal("NOCFG", "cluster_agent_cfg.tvif not set: no tile side to respond on")
  endfunction

  function void fail(string msg);
    rule_breaks++;
    `uvm_error("TILE_RESPONDER", msg)
  endfunction

  // Reset: the registers of every tile; the program and the rows stay.
  task clear();
    foreach (m[k]) begin
      m[k].reset();
      writes[k].delete();
      reads[k].delete();
      answers[k].delete();
      started[k]  = 1'b0;
      running[k]  = 1'b0;
      v.tile_row_rdata[k] <= '0;
      v.tile_done[k]      <= 1'b0;
      v.tile_error[k]     <= 1'b0;
    end
  endtask

  task run_phase(uvm_phase phase);
    clear();
    forever begin
      @(posedge v.clk);
      clocks++;
      if (v.rst_n !== 1'b1) clear();
      else foreach (m[k]) step(k);
    end
  endtask

  function bit busy(int k);
    return running[k] && clocks > start_at[k] && (started[k] || clocks < done_at[k]);
  endfunction

  // One rising edge for tile k: what reaches the memory now, the run, the outputs for the next
  // edge, then the inputs of this clock.
  task step(int k);
    bit            is_busy = busy(k);
    bit            we      = v.tile_row_we[k] === 1'b1;
    bit            re      = v.tile_row_re[k] === 1'b1;
    bit            pwe     = v.tile_prog_we[k] === 1'b1;
    bit            go      = v.tile_start === 1'b1;
    logic [AW-1:0] ff      = v.tile_cfg_ff_base[k];

    // writes and reads that reach the memory at this edge, in the order they were made
    while (writes[k].size() > 0 && writes[k][0].at == clocks) begin
      access_t a = writes[k].pop_front();
      m[k].write_row(m[k].phys(a.field, a.ff_base), a.value);
    end
    if (reads[k].size() > 0 && reads[k][0].at == clocks) begin
      access_t a = reads[k].pop_front();
      a.value = m[k].rows[m[k].phys(a.field, a.ff_base)];
      a.at    = clocks - 2 + ROW_RD_LAT - 1;   // driven here, seen ROW_RD_LAT edges after the read
      answers[k].push_back(a);
    end

    // the run, once the writes of the clock before tile_start and of its clock have landed
    if (started[k] && clocks == start_at[k] + 3) begin
      int unsigned n = m[k].run(ff_run[k]);
      started[k] = 1'b0;
      done_at[k] = start_at[k] + n + 10;
    end

    // outputs, seen at the next edge
    if (answers[k].size() > 0 && answers[k][0].at == clocks) begin
      access_t a = answers[k].pop_front();
      v.tile_row_rdata[k] <= a.value;
    end else begin
      v.tile_row_rdata[k] <= {$urandom, $urandom};
    end
    v.tile_done[k]      <= 1'b0;
    if (running[k] && !started[k] && clocks + 1 == done_at[k]) begin
      v.tile_done[k]  <= 1'b1;
      v.tile_error[k] <= m[k].error;
    end
    if (running[k] && !started[k] && clocks == done_at[k]) running[k] = 1'b0;

    // the inputs of this clock
    if (is_busy && (we || re || pwe))
      fail($sformatf("tile %0d was %s while it ran (clock %0d of its run)", k,
                     pwe ? "loaded" : (we ? "written" : "read"), clocks - start_at[k]));
    if (is_busy && go)
      fail($sformatf("tile %0d got tile_start while it ran", k));
    if (we && re)
      fail($sformatf("tile %0d got a row write and a row read in one clock", k));
    if ((is_busy || go) && ff !== ff_prev[k])
      fail($sformatf("tile %0d: the first flip-flop row changed from %0d to %0d %s", k, ff_prev[k],
                     ff, go ? "in the clock of tile_start" : "while the tile ran"));
    ff_prev[k] = ff;
    if (is_busy) return;

    if (pwe) begin
      m[k].prog[v.tile_prog_addr] = v.tile_prog_wdata;
      n_prog++;
    end
    if (we) begin
      writes[k].push_back('{at: clocks + 2, field: v.tile_row_addr[k], ff_base: ff,
                            value: v.tile_row_wdata});
      n_writes++;
    end else if (re) begin
      reads[k].push_back('{at: clocks + 2, field: v.tile_row_addr[k], ff_base: ff, value: '0});
      n_reads++;
    end
    if (go) begin
      started[k]  = 1'b1;
      running[k]  = 1'b1;
      start_at[k] = clocks;
      ff_run[k]   = ff;
      if (k == 0) n_starts++;
    end
  endtask

  function void report_phase(uvm_phase phase);
    `uvm_info("TILE_RESPONDER", $sformatf("%0d tiles: %0d starts, %0d row writes, %0d row reads, %0d program words, %0d rule breaks",
                                          TILES, n_starts, n_writes, n_reads, n_prog, rule_breaks), UVM_LOW)
  endfunction
endclass
