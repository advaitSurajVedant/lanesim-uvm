class tile_monitor extends uvm_monitor;
  `uvm_component_utils(tile_monitor)
  uvm_analysis_port #(host_obs) ap;
  tile_agent_cfg     cfg;
  virtual lanesim_if t;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(tile_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "tile_agent_cfg not set")
    t = cfg.vif;
  endfunction

  function host_obs make(obs_kind_e kind);
    host_obs o = host_obs::type_id::create("obs");
    o.kind    = kind;
    o.tile    = cfg.tile;
    o.ff_base = t.ff_base;
    return o;
  endfunction

  task run_phase(uvm_phase phase);
    row_t        pending[$];               // rows asked for, waiting for row_rvalid
    bit          running = 1'b0;
    int unsigned clocks  = 0;
    forever begin
      @(posedge t.clk);
      if (t.rst_n !== 1'b1) continue;
      if (t.prog_we === 1'b1 && t.busy !== 1'b1) begin
        host_obs o = make(O_PROG_WRITE);
        o.addr = t.prog_addr;
        o.word = t.prog_wdata;
        ap.write(o);
      end
      if (t.row_we === 1'b1 && t.busy !== 1'b1) begin
        host_obs o = make(O_ROW_WRITE);
        o.field = t.row_addr;
        o.value = t.row_wdata;
        ap.write(o);
      end
      if (t.row_rvalid === 1'b1) begin
        host_obs o = make(O_ROW_READ);
        if (pending.size() == 0) `uvm_error("MON", {cfg.tile, ": row_rvalid with no read outstanding"})
        else begin
          o.field = pending.pop_front();
          o.value = t.row_rdata;
          ap.write(o);
        end
      end
      if (t.row_re === 1'b1 && t.busy !== 1'b1) pending.push_back(t.row_addr);
      if (running) clocks++;
      if (t.start === 1'b1 && t.busy !== 1'b1) begin
        running = 1'b1;
        clocks  = 0;
      end else if (running && t.done === 1'b1) begin
        host_obs o = make(O_RUN);
        o.clocks = clocks;
        o.error  = t.error;
        o.cycles = t.cycles;
        ap.write(o);
        running = 1'b0;
      end
    end
  endtask
endclass
