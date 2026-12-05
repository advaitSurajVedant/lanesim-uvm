class tile_monitor extends uvm_monitor;
  `uvm_component_utils(tile_monitor)
  uvm_analysis_port #(host_obs) ap;
  tile_agent_cfg     cfg;
  virtual tile_if t;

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
    o.ff_base = t.ff_base;
    return o;
  endfunction

  function void event_(port_event_e e);
    host_obs o = make(O_PORT_EVENT);
    o.port_ev = e;
    ap.write(o);
  endfunction

  task run_phase(uvm_phase phase);
    row_t        pending[$];               // rows asked for, waiting for row_rvalid
    bit          running = 1'b0;
    int unsigned clocks  = 0;
    bit          was_wr  = 1'b0, was_rd = 1'b0;   // the row accesses of the clock before
    row_t        was_wr_row;
    bit          in_reset = 1'b0;
    forever begin
      bit is_wr, is_rd;
      @(posedge t.clk);
      if (t.rst_n !== 1'b1) begin
        if (!in_reset) ap.write(make(O_RESET));
        in_reset = 1'b1;
        was_wr   = 1'b0;
        was_rd   = 1'b0;
        continue;
      end
      in_reset = 1'b0;
      is_wr = t.row_we === 1'b1 && t.busy !== 1'b1;
      is_rd = t.row_re === 1'b1 && t.busy !== 1'b1;
      // The run ended before this clock: report it before an access made in the clock of done.
      if (running && t.done === 1'b1) begin
        host_obs o = make(O_RUN);
        o.clocks = clocks + 1;
        o.error  = t.error;
        o.cycles = t.cycles;
        ap.write(o);
        running = 1'b0;
      end
      if (t.start === 1'b1 && t.busy !== 1'b1) begin
        if (was_wr) event_(PE_WR_BEFORE_START);
        if (was_rd) event_(PE_RD_BEFORE_START);
      end
      if (t.done === 1'b1) begin
        if (is_wr) event_(PE_WR_AFTER_DONE);
        if (is_rd) event_(PE_RD_AFTER_DONE);
      end
      if (is_rd && was_wr && t.row_addr == was_wr_row) event_(PE_RD_AFTER_WR);
      was_wr     = is_wr;
      was_rd     = is_rd;
      was_wr_row = t.row_addr;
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
        if (pending.size() == 0) `uvm_error("MON", "row_rvalid with no read outstanding")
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
      end
    end
  endtask
endclass
