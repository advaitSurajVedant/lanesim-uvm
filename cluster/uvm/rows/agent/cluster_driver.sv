// Driver: plays the host on the cluster's ports. One load word, row write or row read per clock;
// reads are pipelined and the monitor pairs each with its answer.
class cluster_driver extends uvm_driver #(cluster_item);
  `uvm_component_utils(cluster_driver)
  cluster_agent_cfg  cfg;
  virtual cluster_if c;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(cluster_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cluster_agent_cfg not set")
    c = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    idle();
    wait (c.rst_n === 1'b1);
    forever begin
      cluster_item it;
      seq_item_port.get_next_item(it);
      case (it.kind)
        C_LOAD:  load(it);
        C_WRITE: write_rows(it);
        C_READ:  read_rows(it);
        C_RUN:   run();
        C_RESET: reset();
      endcase
      seq_item_port.item_done();
    end
  endtask

  task idle();
    c.load_we   <= 1'b0;
    c.row_we    <= 1'b0;
    c.row_re    <= 1'b0;
    c.start     <= 1'b0;
    c.out_re    <= 1'b0;
    c.cycle_end <= 1'b0;
  endtask

  task load(cluster_item it);
    foreach (it.words[i]) begin
      @(negedge c.clk);
      c.load_we    <= 1'b1;
      c.load_sel   <= it.sels[i];
      c.load_tile  <= it.load_tiles[i];
      c.load_addr  <= it.addrs[i];
      c.load_wdata <= it.words[i];
    end
    @(negedge c.clk);
    c.load_we <= 1'b0;
  endtask

  task write_rows(cluster_item it);
    foreach (it.fields[i]) begin
      @(negedge c.clk);
      c.row_we    <= 1'b1;
      c.row_tile  <= it.tiles[i];
      c.row_addr  <= it.fields[i];
      c.row_wdata <= it.values[i];
    end
    @(negedge c.clk);
    c.row_we <= 1'b0;
    if (it.then_run) run_now();   // the run starts in the clock after the last write
  endtask

  task read_rows(cluster_item it);
    foreach (it.fields[i]) begin
      @(negedge c.clk);
      c.row_re   <= 1'b1;
      c.row_tile <= it.tiles[i];
      c.row_addr <= it.fields[i];
    end
    @(negedge c.clk);
    c.row_re <= 1'b0;
    repeat (HOST_RD_LAT + 1) @(negedge c.clk);   // let the last answers come back
  endtask

  task run();
    @(negedge c.clk);
    run_now();
  endtask

  // start in this clock, then wait for done
  task run_now();
    c.start <= 1'b1;
    @(negedge c.clk) c.start <= 1'b0;
    while (c.done !== 1'b1) @(negedge c.clk);
  endtask

  task reset();
    @(negedge c.clk);
    idle();
    c.rst_n = 1'b0;
    repeat (3) @(negedge c.clk);
    c.rst_n = 1'b1;
    @(negedge c.clk);
  endtask
endclass
