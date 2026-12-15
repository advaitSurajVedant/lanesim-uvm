// Driver: loads the split design once through the load port, then for each cycle_item drives the
// cluster and the 64 reference copies of the RTL.
//
// The compiler's output folder (+PROG=<folder>) holds tile<k>/prog.hex and xchg.hex; the rest of
// the map is compiled in (cluster_map_pkg). It counts the clocks of every simulated cycle.
class design_driver extends uvm_driver #(cycle_item);
  `uvm_component_utils(design_driver)
  lanes_cfg            cfg;
  virtual cluster_if   c;
  virtual ref_lanes_if r;

  // Clocks spent per simulated cycle: from start to done, and in total with host I/O. The tiles
  // run on the cluster's clock, so the log line has the tile's wording (tools/regress.py reads it).
  longint unsigned run_clocks = 0, all_clocks = 0, n_cycles = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(lanes_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "lanes_cfg not set")
    if (!uvm_config_db #(virtual cluster_if)::get(this, "", "cluster_vif", c))
      `uvm_fatal("NOCFG", "cluster_vif not set")
    r = cfg.ref_vif;
  endfunction

  function void report_phase(uvm_phase phase);
    if (n_cycles == 0) return;
    `uvm_info("CLOCKS", $sformatf("tile clocks per simulated cycle: %0.1f running the program, %0.1f with host I/O",
                                  real'(run_clocks) / n_cycles, real'(all_clocks) / n_cycles), UVM_NONE)
  endfunction

  task run_phase(uvm_phase phase);
    c.load_we   <= 1'b0;
    c.row_we    <= 1'b0;
    c.row_re    <= 1'b0;
    c.start     <= 1'b0;
    c.out_re    <= 1'b0;
    c.cycle_end <= 1'b0;
    r.ref_clk   <= 1'b0;
    r.sample    <= 1'b0;
    wait (c.rst_n === 1'b1);
    load_design();
    forever begin
      cycle_item it;
      seq_item_port.get_next_item(it);
      drive_cycle(it);
      seq_item_port.item_done();
    end
  endtask

  task load_word(load_sel_e sel, int tile, int addr, logic [LW-1:0] word);
    @(negedge c.clk);
    c.load_we    <= 1'b1;
    c.load_sel   <= sel;
    c.load_tile  <= TW'(tile);
    c.load_addr  <= LAW'(addr);
    c.load_wdata <= word;
  endtask

  task write_row(int tile, logic [RW-1:0] f, logic [LANES-1:0] value);
    @(negedge c.clk);
    c.row_we    <= 1'b1;
    c.row_tile  <= TW'(tile);
    c.row_addr  <= f;
    c.row_wdata <= value;
    @(negedge c.clk);
    c.row_we    <= 1'b0;
  endtask

  // Every tile's program and first flip-flop row, the exchange table, then every starting row.
  task load_design();
    // prog.hex and xchg.hex hold a word in whole bytes a line (the compiler's README): an instruction
    // in 8 * ceil(IW / 8) bits (80 at AW = 10), an entry in 8 * ceil(XW / 8) (32 at AW = 10).
    logic [8 * ((IW + 7) / 8) - 1:0] words [1 << LAW];   // a load address reaches 2^LAW
    logic [8 * ((XW + 7) / 8) - 1:0] entries [1 << LAW]; // the entry in the low XW bits
    for (int k = 0; k < TILES; k++) begin
      $readmemh($sformatf("%s/tile%0d/prog.hex", cfg.prog_file, k), words, 0, N_INSTR[k] - 1);
      for (int i = 0; i < N_INSTR[k]; i++) load_word(LOAD_PROG, k, i, LW'(words[i][IW-1:0]));
      load_word(LOAD_FF_BASE, k, 0, LW'(FF_BASE[k]));
    end
    if (N_XCHG > 0) $readmemh($sformatf("%s/xchg.hex", cfg.prog_file), entries, 0, N_XCHG - 1);
    for (int i = 0; i < N_XCHG; i++) load_word(LOAD_XCHG, 0, i, design_xchg_word(entries[i][XW-1:0]));
    load_word(LOAD_XCHG_LEN, 0, 0, LW'(N_XCHG));
    @(negedge c.clk);
    c.load_we <= 1'b0;
    for (int i = 0; i < N_INIT; i++) write_row(INIT_TILE[i], INIT_FIELD[i], INIT_VALUE[i] ? '1 : '0);
    `uvm_info("LOAD", $sformatf("%s: %0d tiles, longest program %0d instructions, %0d exchange entries, from %s",
                                DESIGN_TOP, TILES, LONGEST, N_XCHG, cfg.prog_file), UVM_LOW)
  endtask

  // One simulated clock cycle for all 64 lanes.
  task drive_cycle(cycle_item it);
    longint unsigned t0 = 0, t_start = 0;
    @(negedge c.clk);
    t0 = clocks_now();
    for (int i = 0; i < LANES; i++) r.in_vec[i] <= it.in_vec[i];

    // Every input row write: one row per input bit and tile that reads it, bit i = lane i.
    for (int w = 0; w < N_IN_WR; w++) begin
      logic [LANES-1:0] row;
      for (int i = 0; i < LANES; i++) row[i] = it.in_vec[i][IN_WR_BIT[w]];
      write_row(IN_WR_TILE[w], IN_WR_FIELD[w], row);
    end

    @(negedge c.clk) c.start <= 1'b1;
    t_start = clocks_now();
    @(negedge c.clk) c.start <= 1'b0;
    do @(negedge c.clk); while (c.done !== 1'b1);
    run_clocks += clocks_now() - t_start;
    if (c.error === 1'b1) `uvm_error("CLUSTER", $sformatf("error is set after run %0d", n_cycles))

    // The output rows, one per clock; each answer comes back HOST_RD_LAT clocks later with
    // row_rvalid.
    for (int k = 0; k < N_OUT; k++) begin
      @(negedge c.clk);
      c.row_tile <= TW'(OUT_TILE[k]);
      c.row_addr <= OUT_FIELD[k];
      c.row_re   <= 1'b1;
      c.out_re   <= 1'b1;
      c.out_idx  <= 16'(k);
    end
    @(negedge c.clk);
    c.row_re    <= 1'b0;
    c.out_re    <= 1'b0;
    repeat (HOST_RD_LAT) @(negedge c.clk);
    c.cycle_end <= 1'b1;
    all_clocks += clocks_now() - t0;
    n_cycles++;
    r.sample    <= 1'b1;
    @(negedge c.clk);
    c.cycle_end <= 1'b0;
    r.sample    <= 1'b0;
    r.ref_clk   <= 1'b1;
    @(negedge c.clk);
    r.ref_clk   <= 1'b0;
  endtask

  function longint unsigned clocks_now();
    return $time / 10;
  endfunction
endclass
