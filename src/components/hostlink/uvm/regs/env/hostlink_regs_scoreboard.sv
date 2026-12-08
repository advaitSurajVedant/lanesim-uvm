// Scoreboard of the register front-end level: the link level's scoreboard, which predicts from
// the cmd and rsp wires every action on the cluster's ports and every result, plus the checks of
// the bus against those wires (uvm/README.md, Register front-end level):
//
//   1. command   From the bus alone it keeps CMD0, CMD1 and CMD2 as stored. Each CMD3 write that
//                ends queues the command the README's mapping makes of it, for its op
//                (want_cmd). Each command on the cmd wires must be the next one, bit for bit, in
//                the same clock.
//   2. result    Each result taken on the rsp wires must come with an RSP1 read that ends in the
//                same clock and returns its bits 63:32. An RSP0 read returns bits 31:0 of the
//                result on the wires in its clock, and only while one waits.
//   3. reads     CMD0 to CMD2 read back the data bits a command takes, CMD3 the fields of the
//                last push at their places, STATUS as the wires show {cmd_ready, rsp_valid} in
//                its clock, SIZES the value the testbench builds it with; writes and partial
//                byte enables 0.
//   4. waits     bus_ready in every clock of a transfer as the register table allows (the bus
//                monitor reports each clock where it was not).
//
// A reset clears CMD0 to CMD3 here as in the RTL.
class hostlink_regs_scoreboard extends hostlink_scoreboard;
  `uvm_component_utils(hostlink_regs_scoreboard)
  uvm_analysis_imp_wire #(hostlink_obs, hostlink_regs_scoreboard)     wire_imp;
  uvm_analysis_imp_bus  #(hostlink_bus_obs, hostlink_regs_scoreboard) bus_imp;

  typedef struct {
    logic [CMD_W-1:0] c;
    realtime     t;
  } tcmd_t;
  typedef struct {
    logic [63:0] v;
    realtime     t;
  } tval_t;

  tcmd_t       bus_cmd[$], wire_cmd[$];      // pushes asked on the bus; commands taken on the wires
  tval_t       bus_take[$], wire_take[$];    // RSP1 reads (v[63:32] = bus_rdata); results taken on the wires
  logic [C_DATA_W-1:0] stored = '0;          // CMD0 to CMD2 as the bus stored them, every bit
  cmd_t                pushed = '0;          // the command of the last push

  // counts
  int unsigned xfers = 0, pushes = 0, takes = 0, cuts = 0, bus_resets = 0;
  int unsigned waited = 0, max_push_wait = 0, max_rsp_wait = 0;
  int unsigned bad_cmd = 0, bad_take = 0, bad_read = 0, bad_wait = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    wire_imp = new("wire_imp", this);
    bus_imp  = new("bus_imp", this);
  endfunction

  function int unsigned bus_mismatches();
    return bad_cmd + bad_take + bad_read + bad_wait;
  endfunction

  function void write_wire(hostlink_obs o);
    tcmd_t c;
    tval_t r;
    case (o.kind)
      OBS_CMD: begin c.c = o.c;     c.t = o.t; wire_cmd.push_back(c);  end
      OBS_RSP: begin r.v = o.value; r.t = o.t; wire_take.push_back(r); end
      default: ;
    endcase
    settle($realtime);
  endfunction

  function void write_bus(hostlink_bus_obs o);
    case (o.kind)
      BUS_XFER:  on_xfer(o);
      BUS_CUT:   cuts++;
      BUS_RESET: begin
        bus_resets++;
        stored = '0;
        pushed = '0;
      end
      BUS_BAD: begin
        bad_wait++;
        err("MISMATCH", $sformatf("bus_ready %0d in a clock of %s where the register table says %0d (cmd_ready %0d, rsp_valid %0d)",
                                  !o.expect_ready, o.xfer_str(), o.expect_ready, o.cmd_ready, o.rsp_valid));
      end
      default: ;
    endcase
    settle($realtime);
  endfunction

  // The command a push makes, from the README's mapping, written with shifts and masks on the
  // numbers: op = CMD3 bits 31:30; tile = the low TILE_W bits of 29:20; for a LOAD, addr = the
  // kind (19:18) above the low LADDR_W bits of 17:0; for any other op, the low ROWF_W bits of
  // 15:0; data = the low DATA_W bits of {CMD2, CMD1, CMD0}.
  function cmd_t want_cmd(logic [REG_W-1:0] cmd3);
    longint unsigned w = cmd3;
    cmd_t c;
    c.op   = cmd_op_e'(w >> C3_OP);
    c.tile = TILE_W'((w >> C3_TILE) % (longint'(1) << TILE_W));
    if (c.op == CMD_LOAD)
      c.addr = ADDR_W'((((w >> C3_KIND) % (longint'(1) << KIND_W)) << LADDR_W) +
                       w % (longint'(1) << LADDR_W));
    else
      c.addr = ADDR_W'(w % (longint'(1) << ROWF_W));
    for (int i = 0; i < DATA_W; i++) c.data[i] = stored[i];
    return c;
  endfunction

  // What a read of register r returns, from the register table.
  function logic [REG_W-1:0] want_read(hostlink_bus_obs o);
    logic [C_DATA_W-1:0] held = '0;
    longint unsigned     w;
    for (int i = 0; i < DATA_W; i++) held[i] = stored[i];
    case (o.reg_sel())
      R_CMD0, R_CMD1, R_CMD2: return held[REG_W * int'(o.reg_sel()) +: REG_W];
      R_CMD3: begin
        w = longint'(pushed.op) << C3_OP | longint'(pushed.tile) << C3_TILE;
        if (pushed.op == CMD_LOAD)
          w |= longint'(pushed.addr >> LADDR_W) << C3_KIND | longint'(pushed.addr) % (longint'(1) << LADDR_W);
        else
          w |= longint'(pushed.addr) % (longint'(1) << ROWF_W);
        return REG_W'(w);
      end
      R_STATUS: return REG_W'({o.cmd_ready, o.rsp_valid});
      R_RSP0:   return o.rsp[REG_W-1:0];
      R_RSP1:   return o.rsp[RSP_W-1:REG_W];
      R_SIZES:  return TB_SIZES;
    endcase
    return '0;
  endfunction

  function void on_xfer(hostlink_bus_obs o);
    logic [REG_W-1:0] want;
    xfers++;
    if (o.waits > 0) waited++;
    want = '0;
    if (o.is_write()) begin
      case (o.reg_sel())
        R_CMD0, R_CMD1, R_CMD2: stored[REG_W * int'(o.reg_sel()) +: REG_W] = o.wdata;
        R_CMD3: begin
          tcmd_t c;
          c.c    = want_cmd(o.wdata);
          c.t    = o.t;
          pushed = c.c;
          bus_cmd.push_back(c);
          pushes++;
          if (o.waits > max_push_wait) max_push_wait = o.waits;
        end
        default: ;
      endcase
    end else if (o.is_read()) begin
      want = want_read(o);
      if (o.reg_sel() inside {R_RSP0, R_RSP1}) begin
        if (o.waits > max_rsp_wait) max_rsp_wait = o.waits;
        if (o.rsp_valid !== 1'b1) begin
          bad_read++;
          err("MISMATCH", $sformatf("%s ended with no result waiting", o.xfer_str()));
        end
      end
      if (o.reg_sel() == R_RSP1) begin
        tval_t r;
        r.v = {o.rdata, 32'b0};
        r.t = o.t;
        bus_take.push_back(r);
      end
    end
    if (o.rdata !== want) begin
      bad_read++;
      err("MISMATCH", $sformatf("%s; expected %h", o.xfer_str(), want));
    end
  endfunction

  // Pair what the bus asked with what the wires did, clock by clock. Anything older than `now`
  // with no partner in its own clock is a mismatch.
  function void settle(realtime now);
    while (bus_cmd.size() > 0 && wire_cmd.size() > 0) begin
      if (bus_cmd[0].t == wire_cmd[0].t) begin
        tcmd_t b = bus_cmd.pop_front(), w = wire_cmd.pop_front();
        if (b.c !== w.c) begin
          bad_cmd++;
          err("MISMATCH", $sformatf("the cmd wires carried %s (%h); the bus pushed %s (%h)",
                                    cmd_str(w.c), w.c, cmd_str(b.c), b.c));
        end
      end else if (bus_cmd[0].t < wire_cmd[0].t) lost_push(bus_cmd.pop_front());
      else extra_cmd(wire_cmd.pop_front());
    end
    while (bus_cmd.size() > 0 && bus_cmd[0].t < now) lost_push(bus_cmd.pop_front());
    while (wire_cmd.size() > 0 && wire_cmd[0].t < now) extra_cmd(wire_cmd.pop_front());

    while (bus_take.size() > 0 && wire_take.size() > 0) begin
      if (bus_take[0].t == wire_take[0].t) begin
        tval_t b = bus_take.pop_front(), w = wire_take.pop_front();
        takes++;
        if (b.v[63:32] !== w.v[63:32]) begin
          bad_take++;
          err("MISMATCH", $sformatf("RSP1 returned %h; the result taken on the rsp wires was %h", b.v[63:32], w.v));
        end
      end else if (bus_take[0].t < wire_take[0].t) lost_take(bus_take.pop_front());
      else extra_take(wire_take.pop_front());
    end
    while (bus_take.size() > 0 && bus_take[0].t < now) lost_take(bus_take.pop_front());
    while (wire_take.size() > 0 && wire_take[0].t < now) extra_take(wire_take.pop_front());
  endfunction

  function void lost_push(tcmd_t b);
    bad_cmd++;
    err("MISMATCH", $sformatf("a CMD3 write ended at %0t ns with no command on the cmd wires: %s lost",
                              b.t, cmd_str(b.c)));
  endfunction
  function void extra_cmd(tcmd_t w);
    bad_cmd++;
    err("MISMATCH", $sformatf("%s on the cmd wires at %0t ns with no CMD3 write ending in that clock",
                              cmd_str(w.c), w.t));
  endfunction
  function void lost_take(tval_t b);
    bad_take++;
    err("MISMATCH", $sformatf("an RSP1 read ended at %0t ns with no result taken on the rsp wires", b.t));
  endfunction
  function void extra_take(tval_t w);
    bad_take++;
    err("MISMATCH", $sformatf("result %h taken on the rsp wires at %0t ns with no RSP1 read ending in that clock",
                              w.v, w.t));
  endfunction

  function void check_phase(uvm_phase phase);
    super.check_phase(phase);
    settle(1.0e18);
  endfunction

  function void report_phase(uvm_phase phase);
    int unsigned link  = bad_port + bad_rsp + lost_port + lost_rsp + bad_state;
    int unsigned mism  = link + bus_mismatches();
    int unsigned paths = (bad_port + lost_port == 0) + (bad_rsp + lost_rsp + bad_state == 0) +
                         (bad_cmd == 0) + (bad_take + bad_read + bad_wait == 0);
    `uvm_info("SCOREBOARD", $sformatf({"\n",
      "  bus transfers      %0d   waited %0d; longest wait: push %0d, result read %0d clocks\n",
      "  bus pushes         %0d   wrong, lost or extra on the cmd wires %0d\n",
      "  bus result takes   %0d   wrong, lost or extra on the rsp wires %0d\n",
      "  bus register reads wrong %0d\n",
      "  bus_ready timing   wrong in %0d clocks\n",
      "  bus resets         %0d   transfers cut %0d\n",
      "  commands taken     %0d\n",
      "  port actions       %0d   wrong or extra %0d, never seen %0d\n",
      "  results            %0d   wrong or extra %0d, never seen %0d\n",
      "  cluster state      %0d rows and load words, %0d differ from the reference\n",
      "  resets             %0d   flushed %0d commands and %0d results\n",
      "  late answers       %0d   <- answers to READs from before a reset, after its release (ignored)\n",
      "  latency READ       %s host clocks (min / mean / max), %0d results\n",
      "  latency RUN        %s host clocks (min / mean / max), %0d results\n",
      "  simulated cycles   %0d   <- RUN results checked\n",
      "  mismatches         %0d   <- link: %0d; bus against wires: %0d\n",
      "  check failures     %0d   <- protocol breaks the cluster model saw\n",
      "  lanes passed       %0d / 4   <- paths with no mismatch: commands to the cluster, results to the host, bus to cmd wires, rsp wires to bus"},
      xfers, waited, max_push_wait, max_rsp_wait, pushes, bad_cmd, takes, bad_take, bad_read, bad_wait,
      bus_resets, cuts, cmds, actions, bad_port, lost_port, results, bad_rsp, lost_rsp,
      ref_rows.size() + ref_loads.size(), bad_state, resets, flushed_port, flushed_rsp, late_answers,
      lat_str(0), lat_n[0], lat_str(1), lat_n[1], runs, mism, link, bus_mismatches(),
      model == null ? 0 : model.check_failures, paths), UVM_NONE)
    if (runs == 0) `uvm_error("SCOREBOARD", "no RUN result was checked")
  endfunction
endclass
