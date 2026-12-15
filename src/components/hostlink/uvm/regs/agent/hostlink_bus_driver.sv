// Bus driver: plays the CPU on hostlink_regs' bus. Each transfer: bus_valid low for a gap (cfg:
// bus_gap_min to bus_gap_max host clocks, plus the item's gap before its first transfer), then
// bus_valid, bus_addr, bus_wdata, bus_wstrb held until bus_ready. With no gap the next transfer
// follows on the next clock.
//
// Like the CPU's program (src/fw/README.md, The driver), it stores only the data registers a
// command needs: a WRITE CMD0 and CMD1, a RUN CMD0, a READ none; a LOAD CMD0 to CMD2 for an
// instruction, CMD0 and CMD1 for a copy entry, CMD0 for a first flip-flop row or a length (the
// cluster's load kinds). It knows what it stored in CMD0 to CMD2 last and skips a store that
// would not change them. A reset clears that (the registers reset to 0). When rst_n falls the
// driver drops bus_valid at once, as a CPU in reset would, ends the item as aborted and waits for
// the reset to end before its next transfer.
class hostlink_bus_driver extends uvm_driver #(hostlink_bus_item);
  `uvm_component_utils(hostlink_bus_driver)
  hostlink_regs_cfg        cfg;
  virtual hostlink_regs_if b;

  logic [31:0] shadow [DATA_REGS];     // CMD0 to CMD2 as the program last stored them

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    hostlink_cfg c;
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", c) || !$cast(cfg, c))
      `uvm_fatal("NOCFG", "hostlink_regs_cfg not set")
    b = cfg.bvif;
  endfunction

  task run_phase(uvm_phase phase);
    shadow = '{default: '0};
    b.bus_valid <= 1'b0;
    b.bus_addr  <= '0;
    b.bus_wdata <= '0;
    b.bus_wstrb <= '0;
    fork
      forever begin
        @(negedge b.rst_n);
        cfg.resets++;
        shadow = '{default: '0};
        b.bus_valid <= 1'b0;
      end
    join_none
    @(negedge b.host_clk);
    forever begin
      hostlink_bus_item it;
      seq_item_port.get_next_item(it);
      it.waits = 0; it.transfers = 0; it.aborted = 1'b0; it.rdata = '0; it.result = '0;
      it.epoch = cfg.resets;
      do_item(it);
      seq_item_port.item_done();
    end
  endtask

  task do_item(hostlink_bus_item it);
    logic [31:0] r;
    bit          ok;
    int unsigned pre = it.gap;
    case (it.job)
      BUS_CMD: begin
        int unsigned n = needs(it.c);
        for (int k = 0; k < n; k++) begin
          logic [REG_W-1:0] w = it.f.data[REG_W * k +: REG_W];
          if (it.all_stores || shadow[k] !== w) begin
            xfer(reg_addr(regs_e'(k)), w, 4'b1111, pre, it, r, ok);
            pre = 0;
            if (!ok) return;
          end
        end
        xfer(reg_addr(R_CMD3), cmd3_word(it.f), 4'b1111, pre, it, r, ok);
      end
      BUS_RESULT: begin
        if (!it.rsp1_only) begin
          xfer(reg_addr(R_RSP0), '0, 4'b0000, pre, it, r, ok);
          if (!ok) return;
          it.result[31:0] = r;
          pre = 0;
        end
        xfer(reg_addr(R_RSP1), '0, 4'b0000, pre, it, r, ok);
        if (ok) it.result[63:32] = r;
      end
      default: begin
        xfer(it.addr, it.wdata, it.wstrb, pre, it, r, ok);
        it.rdata = r;
      end
    endcase
  endtask

  // The data registers c needs, from CMD0 up: a WRITE its row (2), a RUN its N (1), a READ none;
  // a LOAD all 3 for an instruction, 2 for a copy entry (cluster_pkg::XL_W bits), 1 for a first
  // flip-flop row or a length.
  function int unsigned needs(cmd_t c);
    case (c.op)
      CMD_WRITE: return ROW_W / REG_W;
      CMD_RUN:   return 1;
      CMD_READ:  return 0;
      default: begin
        int unsigned kind = c.addr >> LADDR_W;
        return kind == int'(cluster_pkg::LOAD_PROG) ? DATA_REGS :
               kind == int'(cluster_pkg::LOAD_XCHG) ? cluster_pkg::XL_W / REG_W : 1;
      end
    endcase
  endfunction

  // One transfer. Starts and ends at a falling edge of host_clk.
  task xfer(logic [31:0] addr, logic [31:0] wdata, logic [3:0] wstrb, int unsigned pre,
            hostlink_bus_item it, output logic [31:0] rdata, output bit ok);
    int unsigned gap = pre + $urandom_range(cfg.bus_gap_max, cfg.bus_gap_min);
    int unsigned r0  = cfg.resets;
    ok    = 1'b0;
    rdata = '0;
    if (gap > 0) begin
      b.bus_valid <= 1'b0;
      repeat (gap) @(negedge b.host_clk);
    end
    while (b.rst_n !== 1'b1) @(negedge b.host_clk);
    if (cfg.resets != r0) begin                  // a reset came during the gap
      it.aborted = 1'b1;
      return;
    end
    b.bus_valid <= 1'b1;
    b.bus_addr  <= addr;
    b.bus_wdata <= wdata;
    b.bus_wstrb <= wstrb;
    forever begin
      @(posedge b.host_clk or negedge b.rst_n);
      if (b.rst_n !== 1'b1 || cfg.resets != r0) begin
        b.bus_valid <= 1'b0;
        it.aborted = 1'b1;
        @(negedge b.host_clk);
        return;
      end
      if (b.bus_ready === 1'b1) break;
      it.waits++;
    end
    rdata = b.bus_rdata;
    it.transfers++;
    it.epoch = cfg.resets;
    if (wstrb == 4'b1111 && int'(addr[4:2]) < DATA_REGS) shadow[addr[4:2]] = wdata;
    @(negedge b.host_clk);
    b.bus_valid <= 1'b0;                         // unless the next transfer follows at once
    ok = 1'b1;
  endtask
endclass
