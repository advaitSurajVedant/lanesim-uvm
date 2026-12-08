// Bus monitor: passive, on the host clock. Reports every transfer that ends (with its waits and
// the wires between hostlink_regs and hostlink in that clock), every transfer cut by a reset,
// every fall of rst_n with what was waiting on the bus, and every clock of a transfer in which
// bus_ready was not what the register table allows:
//   CMD3 write   may end when cmd_ready is high
//   RSP0, RSP1   may end when rsp_valid is high
//   any other    ends at once
//   none         ends while rst_n is low or in the first clock after it rises
// It also reports, as errors of the bus agent, a master that changes a transfer before it ends.
class hostlink_bus_monitor extends uvm_monitor;
  `uvm_component_utils(hostlink_bus_monitor)
  uvm_analysis_port #(hostlink_bus_obs) ap;
  hostlink_regs_cfg        cfg;
  virtual hostlink_regs_if b;
  virtual hostlink_if      v;

  bit          active = 1'b0;            // a transfer has started and not ended
  logic [31:0] addr, wdata;
  logic [3:0]  wstrb;
  int unsigned waits;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    hostlink_cfg c;
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", c) || !$cast(cfg, c))
      `uvm_fatal("NOCFG", "hostlink_regs_cfg not set")
    b = cfg.bvif;
    v = cfg.vif;
  endfunction

  function hostlink_bus_obs make(bus_obs_e kind);
    hostlink_bus_obs o = hostlink_bus_obs::type_id::create("obs");
    o.kind  = kind;
    o.t     = $realtime;
    o.addr  = addr;
    o.wdata = wdata;
    o.wstrb = wstrb;
    o.rdata = '0;
    o.waits = waits;
    o.cmd_ready = v.cmd_ready;
    o.rsp_valid = v.rsp_valid;
    o.rsp       = v.rsp;
    return o;
  endfunction

  function bit is_push();
    return wstrb == 4'b1111 && regs_e'(addr[4:2]) == R_CMD3;
  endfunction
  function bit is_rsp_read();
    return wstrb == 4'b0000 && regs_e'(addr[4:2]) inside {R_RSP0, R_RSP1};
  endfunction

  task run_phase(uvm_phase phase);
    fork
      watch_reset();
      watch_bus();
    join
  endtask

  task watch_reset();
    forever begin
      hostlink_bus_obs o;
      @(negedge b.rst_n);
      o = make(BUS_RESET);
      o.in_push = active && is_push();
      o.in_read = active && is_rsp_read();
      ap.write(o);
      if (active) ap.write(make(BUS_CUT));
      active = 1'b0;
    end
  endtask

  task watch_bus();
    int unsigned since_rst = 0;          // clocks sampled with rst_n high, this one included
    forever begin
      @(posedge b.host_clk);
      if (b.rst_n !== 1'b1) begin
        since_rst = 0;
        active    = 1'b0;
        if (b.bus_ready === 1'b1) begin
          hostlink_bus_obs o = make(BUS_BAD);
          o.expect_ready = 1'b0;
          ap.write(o);
        end
        continue;
      end
      if (since_rst < 2) since_rst++;
      if (b.bus_valid !== 1'b1) begin
        if (active) `uvm_error("BUS_AGENT", "the master dropped bus_valid before bus_ready")
        active = 1'b0;
        if (b.bus_ready === 1'b1) begin
          hostlink_bus_obs o = make(BUS_BAD);
          o.expect_ready = 1'b0;
          ap.write(o);
        end
        continue;
      end
      if (!active) begin
        active = 1'b1;
        addr   = b.bus_addr;
        wdata  = b.bus_wdata;
        wstrb  = b.bus_wstrb;
        waits  = 0;
      end else if (b.bus_addr !== addr || b.bus_wdata !== wdata || b.bus_wstrb !== wstrb) begin
        `uvm_error("BUS_AGENT", "the master changed a transfer before bus_ready")
      end
      begin
        bit can = since_rst >= 2 && (is_push() ? v.cmd_ready === 1'b1 :
                                     is_rsp_read() ? v.rsp_valid === 1'b1 : 1'b1);
        if ((b.bus_ready === 1'b1) != can) begin
          hostlink_bus_obs o = make(BUS_BAD);
          o.expect_ready = can;
          ap.write(o);
        end
      end
      if (b.bus_ready === 1'b1) begin
        hostlink_bus_obs o = make(BUS_XFER);
        o.rdata = b.bus_rdata;
        ap.write(o);
        active = 1'b0;
      end else begin
        waits++;
      end
    end
  endtask
endclass
