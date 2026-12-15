// Driver: loads the program once, then for each cycle_item drives the tile and the reference
class lanes_driver extends uvm_driver #(cycle_item);
  `uvm_component_utils(lanes_driver)
  lanes_cfg            cfg;
  virtual tile_if   t;
  virtual ref_lanes_if r;

  // Tile clocks spent per simulated cycle: running the program, and in total with host I/O.
  longint unsigned run_clocks = 0, all_clocks = 0, n_cycles = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(lanes_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "lanes_cfg not set")
    t = cfg.tile_vif;
    r = cfg.ref_vif;
  endfunction

  function void report_phase(uvm_phase phase);
    if (n_cycles == 0) return;
    `uvm_info("CLOCKS", $sformatf("tile clocks per simulated cycle: %0.1f running the program, %0.1f with host I/O",
                                  real'(run_clocks) / n_cycles, real'(all_clocks) / n_cycles), UVM_NONE)
  endfunction

  task run_phase(uvm_phase phase);
    t.prog_we   <= 1'b0;
    t.row_we    <= 1'b0;
    t.row_re    <= 1'b0;
    t.start     <= 1'b0;
    t.out_re    <= 1'b0;
    t.cycle_end <= 1'b0;
    r.ref_clk   <= 1'b0;
    r.sample    <= 1'b0;
    wait (t.rst_n === 1'b1);
    load_program();
    forever begin
      cycle_item it;
      seq_item_port.get_next_item(it);
      drive_cycle(it);
      seq_item_port.item_done();
    end
  endtask

  task write_row(logic [RW-1:0] f, logic [LANES-1:0] value);
    @(negedge t.clk);
    t.row_we    <= 1'b1;
    t.row_addr  <= f;
    t.row_wdata <= value;
    @(negedge t.clk);
    t.row_we    <= 1'b0;
  endtask

  // Program, constant rows, and every flip-flop's starting value (both banks).
  task load_program();
    // prog.hex holds an instruction in whole bytes (the compiler's README): 80 bits at AW = 10.
    logic [8 * ((IW + 7) / 8) - 1:0] words [DEFAULT_PROG_DEPTH];
    $readmemh(cfg.prog_file, words, 0, N_INSTR - 1);
    for (int i = 0; i < N_INSTR; i++) begin
      @(negedge t.clk);
      t.prog_we    <= 1'b1;
      t.prog_addr  <= $clog2(DEFAULT_PROG_DEPTH)'(i);
      t.prog_wdata <= words[i][IW-1:0];
    end
    @(negedge t.clk);
    t.prog_we <= 1'b0;
    for (int k = 0; k < N_INIT; k++) write_row(INIT_FIELD[k], INIT_VALUE[k] ? '1 : '0);
    `uvm_info("LOAD", $sformatf("%s: %0d instructions from %s, %0d rows initialised",
                                DESIGN_TOP, N_INSTR, cfg.prog_file, N_INIT), UVM_LOW)
  endtask

  // One simulated clock cycle for all 64 lanes.
  task drive_cycle(cycle_item it);
    longint unsigned t0 = 0, t_start = 0;
    @(negedge t.clk);
    t0 = clocks_now();
    // The reference RTL copies get the same inputs, lane by lane.
    for (int i = 0; i < LANES; i++) r.in_vec[i] <= it.in_vec[i];

    // The tile gets them transposed: one row per input bit, bit i of the row = lane i.
    for (int k = 0; k < N_IN; k++) begin
      logic [LANES-1:0] row;
      for (int i = 0; i < LANES; i++) row[i] = it.in_vec[i][k];
      write_row(IN_FIELD[k], row);
    end

    // Run the program once.
    @(negedge t.clk) t.start <= 1'b1;
    t_start = clocks_now();
    @(negedge t.clk) t.start <= 1'b0;
    do @(negedge t.clk); while (t.done !== 1'b1);
    run_clocks += clocks_now() - t_start;
    if (t.error === 1'b1) `uvm_error("TILE", $sformatf("error is set after run %0d", n_cycles))

    // Read the output rows, one per clock. Each answer comes back ROW_RD_LAT clocks later with
    // row_rvalid; the monitor pairs it with the out_idx it saw go out.
    for (int k = 0; k < N_OUT; k++) begin
      @(negedge t.clk);
      t.row_addr <= OUT_FIELD[k];
      t.row_re   <= 1'b1;
      t.out_re   <= 1'b1;
      t.out_idx  <= 16'(k);
    end
    @(negedge t.clk);
    t.row_re    <= 1'b0;
    t.out_re    <= 1'b0;
    repeat (ROW_RD_LAT) @(negedge t.clk);     // the last answers are in
    t.cycle_end <= 1'b1;
    all_clocks += clocks_now() - t0;
    n_cycles++;
    r.sample    <= 1'b1;     // reference outputs have settled; sample before its clock edge
    @(negedge t.clk);
    t.cycle_end <= 1'b0;
    r.sample    <= 1'b0;
    r.ref_clk   <= 1'b1;     // the clock edge for the 64 reference copies
    @(negedge t.clk);
    r.ref_clk   <= 1'b0;
  endtask

  // Tile clocks since time 0 (the clock period is 10 time units).
  function longint unsigned clocks_now();
    return $time / 10;
  endfunction
endclass
