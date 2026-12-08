// Bus driver: plays the CPU on hostlink_regs' bus. Each transfer: bus_valid low for a gap (cfg:
// bus_gap_min to bus_gap_max host clocks, plus the item's gap before its first transfer), then
// bus_valid, bus_addr, bus_wdata, bus_wstrb held until bus_ready. With no gap the next transfer
// follows on the next clock.
//
// Like the CPU's program, it knows what it stored in CMD0 and CMD1 last and skips a store that
// would not change them. A reset clears that (the registers reset to 0). When rst_n falls the
// driver drops bus_valid at once, as a CPU in reset would, ends the item as aborted and waits for
// the reset to end before its next transfer.
class hostlink_bus_driver extends uvm_driver #(hostlink_bus_item);
  `uvm_component_utils(hostlink_bus_driver)
  hostlink_regs_cfg        cfg;
  virtual hostlink_regs_if b;

  logic [31:0] shadow [2];             // CMD0, CMD1 as the program last stored them

  localparam logic [31:0] A_CMD0 = 32'h00, A_CMD1 = 32'h04, A_CMD2 = 32'h08, A_RSP0 = 32'h10,
                          A_RSP1 = 32'h14;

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
        // which of CMD0, CMD1 the command needs: a WRITE or LOAD both, a RUN CMD0 (its N), a READ none
        bit need [2] = '{it.c.op != CMD_READ, it.c.op == CMD_WRITE || it.c.op == CMD_LOAD};
        logic [CMD_W-1:0] bits = it.c;
        for (int k = 0; k < 2; k++) begin
          if (need[k] && (it.all_stores || shadow[k] !== bits[32 * k +: 32])) begin
            xfer(k == 0 ? A_CMD0 : A_CMD1, bits[32 * k +: 32], 4'b1111, pre, it, r, ok);
            pre = 0;
            if (!ok) return;
          end
        end
        xfer(A_CMD2, 32'(bits[CMD_W-1:64]), 4'b1111, pre, it, r, ok);
      end
      BUS_RESULT: begin
        if (!it.rsp1_only) begin
          xfer(A_RSP0, '0, 4'b0000, pre, it, r, ok);
          if (!ok) return;
          it.result[31:0] = r;
          pre = 0;
        end
        xfer(A_RSP1, '0, 4'b0000, pre, it, r, ok);
        if (ok) it.result[63:32] = r;
      end
      default: begin
        xfer(it.addr, it.wdata, it.wstrb, pre, it, r, ok);
        it.rdata = r;
      end
    endcase
  endtask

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
    if (wstrb == 4'b1111 && addr[4:2] <= 3'd1) shadow[addr[2]] = wdata;
    @(negedge b.host_clk);
    b.bus_valid <= 1'b0;                         // unless the next transfer follows at once
    ok = 1'b1;
  endtask
endclass
