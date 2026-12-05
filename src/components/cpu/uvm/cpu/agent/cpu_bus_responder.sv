// Bus responder: plays the external bus (src/components/cpu/README.md, Transfers). Reactive, with a memory of
// its own. On the falling edge of clk it sees bus_valid; a new transfer waits wait_min to
// wait_max clocks (cfg; 0 clocks with chance 100 - p_wait %), then gets bus_ready for one clock
// with bus_rdata from the memory, and a write goes into the memory with its byte enables.
// While no transfer is asked for, bus_ready is random and bus_rdata is junk: the cpu must
// ignore them (rule 3).
//
// It also checks the bus rule it relies on: a waiting transfer keeps bus_valid, the address,
// the data and the byte enables until bus_ready (rule 1). A break counts as a check failure and
// the transfer is dropped. rst_n low drops a waiting transfer, as the specification says.
//
// Words never written read as a fixed function of the address. A sequence presets the mailbox
// words with poke().
class cpu_bus_responder extends uvm_component;
  `uvm_component_utils(cpu_bus_responder)
  cpu_cfg        cfg;
  virtual cpu_if v;

  logic [31:0]   mem [logic [29:0]];
  int unsigned   check_failures = 0;
  int unsigned   transfers = 0;
  bit            busy = 1'b0;            // a transfer is waiting for bus_ready
  logic [31:0]   held_addr, held_wdata;
  logic [3:0]    held_wstrb;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(cpu_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cpu_cfg not set")
    v = cfg.vif;
  endfunction

  function logic [31:0] peek(logic [31:0] addr);
    if (mem.exists(addr[31:2])) return mem[addr[31:2]];
    return {addr[17:2], ~addr[17:2]} ^ 32'h5a5a_a5a5;
  endfunction

  function void poke(logic [31:0] addr, logic [31:0] data);
    mem[addr[31:2]] = data;
  endfunction

  function int unsigned pick_wait();
    if (cfg.wait_max == 0 || $urandom_range(99) >= cfg.p_wait) return 0;
    return $urandom_range(cfg.wait_max, cfg.wait_min);
  endfunction

  function void fail_check(string msg);
    check_failures++;
    if (check_failures <= 10) `uvm_error("BUS_RULE", msg)
  endfunction

  task run_phase(uvm_phase phase);
    int unsigned left = 0;
    v.bus_ready <= 1'b0;
    v.bus_rdata <= '0;
    forever begin
      @(negedge v.clk);
      if (v.rst_n !== 1'b1) begin
        busy = 1'b0;
        v.bus_ready <= 1'b0;
        continue;
      end
      if (busy && v.bus_valid !== 1'b1) begin
        fail_check($sformatf("bus_valid fell while the transfer to %h waited for bus_ready", held_addr));
        busy = 1'b0;
      end else if (busy && (v.bus_addr !== held_addr || v.bus_wdata !== held_wdata ||
                            v.bus_wstrb !== held_wstrb)) begin
        fail_check($sformatf("the transfer to %h changed while it waited for bus_ready", held_addr));
      end
      if (!busy && v.bus_valid === 1'b1) begin
        busy       = 1'b1;
        left       = pick_wait();
        held_addr  = v.bus_addr;
        held_wdata = v.bus_wdata;
        held_wstrb = v.bus_wstrb;
      end
      if (!busy) begin
        v.bus_ready <= 1'($urandom_range(1));
        v.bus_rdata <= $urandom;
      end else if (left > 0) begin
        left--;
        v.bus_ready <= 1'b0;
        v.bus_rdata <= $urandom;
      end else begin
        logic [31:0] w = peek(held_addr);
        v.bus_ready <= 1'b1;
        v.bus_rdata <= w;
        for (int b = 0; b < 4; b++)
          if (held_wstrb[b]) w[8*b +: 8] = held_wdata[8*b +: 8];
        if (held_wstrb != '0) poke(held_addr, w);
        transfers++;
        busy = 1'b0;
      end
    end
  endtask
endclass
