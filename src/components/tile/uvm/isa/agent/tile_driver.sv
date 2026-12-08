class tile_driver extends uvm_driver #(host_item);
  `uvm_component_utils(tile_driver)
  tile_agent_cfg     cfg;
  virtual tile_if t;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(tile_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "tile_agent_cfg not set")
    t = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    t.prog_we <= 1'b0;
    t.row_we  <= 1'b0;
    t.row_re  <= 1'b0;
    t.start   <= 1'b0;
    t.ff_base <= '0;
    wait (t.rst_n === 1'b1);
    forever begin
      host_item it;
      seq_item_port.get_next_item(it);
      case (it.kind)
        H_PROG:  load(it);
        H_WRITE: write_rows(it);
        H_RUN:   run(it);
        H_READ:  read_rows(it);
        H_RESET: reset();
      endcase
      seq_item_port.item_done();
    end
  endtask

  task load(host_item it);
    @(negedge t.clk);
    t.ff_base <= it.ff_base;
    foreach (it.words[i]) begin
      t.prog_we    <= 1'b1;
      t.prog_addr  <= $clog2(DEFAULT_PROG_DEPTH)'(i);
      t.prog_wdata <= it.words[i];
      @(negedge t.clk);
    end
    t.prog_we <= 1'b0;
  endtask

  // An item with no_gap starts in the clock right after the previous one: no first wait.
  task write_rows(host_item it);
    if (!it.no_gap) @(negedge t.clk);
    foreach (it.fields[i]) begin
      t.row_we    <= 1'b1;
      t.row_addr  <= it.fields[i];
      t.row_wdata <= it.values[i];
      @(negedge t.clk);
    end
    t.row_we <= 1'b0;
  endtask

  task run(host_item it);
    if (!it.no_gap) @(negedge t.clk);
    t.start <= 1'b1;
    @(negedge t.clk) t.start <= 1'b0;
    while (t.done !== 1'b1) @(negedge t.clk);
  endtask

  // Reset the tile for 2 clocks: error, bank and cycles go back to 0. The rows and the program
  // stay (the RAMs have no reset).
  task reset();
    @(negedge t.clk);
    t.rst_n <= 1'b0;
    repeat (2) @(negedge t.clk);
    t.rst_n <= 1'b1;
  endtask

  // Reads are pipelined: one row_re per clock; the monitor pairs each with its row_rvalid.
  // With no_wait it returns at once, so the next item can start in the next clock while the
  // answers are still on their way.
  task read_rows(host_item it);
    if (!it.no_gap) @(negedge t.clk);
    foreach (it.fields[i]) begin
      t.row_re   <= 1'b1;
      t.row_addr <= it.fields[i];
      @(negedge t.clk);
    end
    t.row_re <= 1'b0;
    if (!it.no_wait) repeat (ROW_RD_LAT + 1) @(negedge t.clk);   // let the last answers come back
  endtask
endclass
