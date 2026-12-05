// Scoreboard: the memory-map model (cpu_model) predicts, clock by clock, what the wrapper must do
// with the core's request, and this compares it with what the wrapper did.
//
// The two monitors report every rising edge of clk; the reports of one edge are paired by their
// clock number. For the request the core monitor saw at that edge:
//
//   answer      RAM, status, value, unmapped: ready in the same clock. External: ready =
//               bus_ready of that clock.
//   read data   when ready and a read: the model's word (RAM, status, value), bus_rdata of that
//               clock (external), 0 (unmapped)
//   bus         external request: bus_valid with the core's address, data and byte enables.
//               Any other request, or none: bus_valid low
//   state       a finished write goes into the model; an unmapped access or the core's trap
//               sets the model's fault
//   pins        done, pass, fail, value and fault at this edge must equal the model as it was
//               after the edge before
//
// An edge with rst_n low: every pin and bus_valid must be low; the model's registers clear,
// its RAM stays. Every difference is a mismatch.
class cpu_scoreboard extends uvm_component;
  `uvm_component_utils(cpu_scoreboard)
  uvm_analysis_imp #(cpu_obs, cpu_scoreboard) imp;
  cpu_cfg           cfg;
  cpu_bus_responder resp;                  // set by the env, for its check failures
  cpu_coverage      cov;                   // set by the env
  cpu_model         model;

  cpu_obs      core_q[$], pins_q[$];

  // counts
  longint      clocks = 0, transfers = 0, ext_transfers = 0, writes = 0;
  int unsigned runs = 0, runs_ok = 0, mismatches = 0, traps = 0;
  longint      progress = 0;               // finished transfers
  int unsigned messages = 0, max_messages = 20;
  bit          prev_trap = 1'b0;

  // value as the pins showed it, and the clock it changed (cpu_perf_test reads these)
  logic [31:0] value_seen[$];
  longint      value_cyc[$];
  logic [31:0] last_value = '0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    imp = new("imp", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(cpu_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cpu_cfg not set")
    model = cpu_model::type_id::create("model");
  endfunction

  function void mismatch(string msg);
    mismatches++;
    if (messages++ < max_messages) `uvm_error("MISMATCH", msg)
  endfunction

  // A program's RAM image, read by the model when a sequence loads a program into the cpu.
  function void load(string file);
    model.load(file);
  endfunction

  // A sequence ended a run: ok says whether it ended as it must.
  function void run_ended(bit ok);
    runs++;
    if (ok) runs_ok++;
  endfunction

  function void write(cpu_obs o);
    case (o.kind)
      OBS_CORE:  core_q.push_back(o);
      OBS_PINS:  pins_q.push_back(o);
      OBS_RESET: if (cov != null) cov.sample_reset(o);
    endcase
    while (core_q.size() > 0 && pins_q.size() > 0) begin
      cpu_obs c = core_q.pop_front();
      cpu_obs p = pins_q.pop_front();
      if (c.cyc != p.cyc) begin
        `uvm_fatal("PAIRING", $sformatf("monitor reports of clocks %0d and %0d paired", c.cyc, p.cyc))
      end
      check_clock(c, p);
    end
  endfunction

  function void check_pins(cpu_obs p, logic [2:0] st, logic [31:0] val, bit flt, string when);
    if ({p.fail, p.pass, p.done} !== st || p.value !== val || p.fault !== flt)
      mismatch($sformatf("clock %0d%s: pins done %0d pass %0d fail %0d value %h fault %0d; expected %0d %0d %0d %h %0d",
                         p.cyc, when, p.done, p.pass, p.fail, p.value, p.fault,
                         st[0], st[1], st[2], val, flt));
  endfunction

  function void check_clock(cpu_obs c, cpu_obs p);
    map_region_e r;
    if (!c.rst_n || !p.rst_n) begin
      check_pins(p, '0, '0, 1'b0, " (in reset)");
      if (p.bus_valid) mismatch($sformatf("clock %0d: bus_valid high in reset", p.cyc));
      model.reset();
      prev_trap = 1'b0;
      return;
    end
    clocks++;
    check_pins(p, model.status, model.value, model.fault, "");
    if (p.value !== last_value) begin
      value_seen.push_back(p.value);
      value_cyc.push_back(p.cyc);
      last_value = p.value;
    end

    if (!c.valid) begin
      if (p.bus_valid)
        mismatch($sformatf("clock %0d: bus_valid high with no request from the core (address %h)",
                           p.cyc, p.bus_addr));
    end else begin
      r = cpu_model::region(c.addr);
      // the bus
      if (r == MAP_EXT) begin
        if (!p.bus_valid || p.bus_addr !== c.addr || p.bus_wdata !== c.wdata || p.bus_wstrb !== c.wstrb)
          mismatch($sformatf("clock %0d: external request %h data %h strobes %b; bus valid %0d %h data %h strobes %b",
                             p.cyc, c.addr, c.wdata, c.wstrb, p.bus_valid, p.bus_addr, p.bus_wdata, p.bus_wstrb));
      end else if (p.bus_valid) begin
        mismatch($sformatf("clock %0d: bus_valid high for the %s address %h", p.cyc, r.name(), c.addr));
      end
      // the answer
      if (c.ready !== (r == MAP_EXT ? p.bus_ready : 1'b1))
        mismatch($sformatf("clock %0d: ready %0d to a request for %h (%s), expected %0d", p.cyc,
                           c.ready, c.addr, r.name(), r == MAP_EXT ? p.bus_ready : 1'b1));
      // a finished transfer
      if (c.ready) begin
        transfers++;
        progress++;
        if (c.wstrb == '0) begin
          logic [31:0] want = r == MAP_EXT ? p.bus_rdata : model.read(c.addr);
          if (c.rdata !== want)
            mismatch($sformatf("clock %0d: %s read of %h (%s) gave the core %h, expected %h", p.cyc,
                               c.instr ? "instruction" : "data", c.addr, r.name(), c.rdata, want));
        end else begin
          writes++;
          `uvm_info("WRITE", $sformatf("clock %0d: write %h data %h strobes %b", p.cyc, c.addr,
                                       c.wdata, c.wstrb), UVM_DEBUG)
        end
        if (r == MAP_EXT) ext_transfers++;
        else model.access(c.addr, c.wdata, c.wstrb);
        if (cov != null) cov.sample_transfer(r, c.wstrb, c.instr, r == MAP_EXT ? p.waits : 0);
      end
    end

    // the core's trap sets fault in the next clock
    if (c.trap) begin
      model.fault = 1'b1;
      if (!prev_trap) begin
        traps++;
        `uvm_info("TRAP", $sformatf("clock %0d: the core trapped at pc %h: %s", p.cyc, c.pc,
                                    trap_cause(c.pc).name()), UVM_HIGH)
        if (cov != null) cov.sample_trap(trap_cause(c.pc));
      end
    end
    prev_trap = c.trap;
  endfunction

  // Coverage only: what made the core trap, from the instruction at its pc. A misaligned pc is
  // a jump to a misaligned target; a load, store, jump or branch traps only when misaligned;
  // anything else is an illegal instruction (or ebreak, ecall).
  function cause_e trap_cause(logic [31:0] pc);
    logic [31:0] insn;
    if (pc[1:0] != 2'b00) return CAUSE_MISALIGNED;
    if (cpu_model::region(pc) != MAP_RAM) return CAUSE_ILLEGAL;
    insn = model.ram[pc[$clog2(RAM_WORDS)+1:2]];
    if (insn[6:0] inside {7'h03, 7'h23, 7'h63, 7'h67, 7'h6f}) return CAUSE_MISALIGNED;
    return CAUSE_ILLEGAL;
  endfunction

  function void report_phase(uvm_phase phase);
    int unsigned bus_fails = resp == null ? 0 : resp.check_failures;
    `uvm_info("SCOREBOARD", $sformatf({"\n",
      "  transfers          %0d   writes %0d, external %0d\n",
      "  traps              %0d\n",
      "  simulated cycles   %0d   <- clocks checked, rst_n high\n",
      "  mismatches         %0d   <- the wrapper did not do what the memory-map model predicts\n",
      "  check failures     %0d   <- runs that did not end as they must, bus rule breaks the responder saw\n",
      "  lanes passed       %0d / %0d   <- runs that ended as they must"},
      transfers, writes, ext_transfers, traps, clocks, mismatches, (runs - runs_ok) + bus_fails,
      runs_ok, runs), UVM_NONE)
    if (runs == 0) `uvm_error("SCOREBOARD", "no run ended")
  endfunction
endclass
