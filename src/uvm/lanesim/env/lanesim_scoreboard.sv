// The scoreboard: checks K0 to K5 (src/uvm/README.md, Machine, How correctness is decided).
//
//   K0 Load      the cycle monitor's load (program memories, cfg_ff_base, table, length) against the image;
//                every load of SIZES the bus monitor saw against the machine's sizes word (every run)
//   K1 Commands  every command on the hostlink's command port against the plan model's list; in a run
//                that must end with code 1, detail 1 or 2, no command at all
//   K2 Rows      every flip-flop's current row, every mailbox, every output row against the reference
//   K3 Results   every RUN and READ result against the plan and the reference
//   K4 End       the pins against the end the plan model gives from the reference, and the tiles
//                in error at the end (the probe) against the expected ones: none in a compared run;
//                in every run whose sizes word the stream monitor saw, refused (code 1, detail 2) if
//                and only if the plan model's accept rule refuses that word on this machine
//   K5 Counts    simulated cycles, commands and results, all accounted for at the end
//
// A sequence states each run before it starts (start_run): the image, the plan, compared or not,
// the reference copy. The reference has run that copy's plan by then; its monitor's reports are
// kept per copy. Not compared runs are judged by K4 alone. Every check is counted apart; the sum
// is printed as `mismatches` for tools/regress.py, with `simulated cycles` (compared, K2),
// `lanes passed` (no K2 or K3 mismatch), `check failures` (check-output bits read as 1) and
// `judged` (ends judged).
// It also counts the image's words taken since the last reset (`takes`, from the stream
// monitor), which lanesim_reset_vseq reads to cut a run in the stream.
`uvm_analysis_imp_decl(_ls_cmd)
`uvm_analysis_imp_decl(_ls_rsp)
`uvm_analysis_imp_decl(_ls_cyc)
`uvm_analysis_imp_decl(_ls_ref)
`uvm_analysis_imp_decl(_ls_stream)
`uvm_analysis_imp_decl(_ls_bus)

class lanesim_scoreboard extends uvm_component;
  `uvm_component_utils(lanesim_scoreboard)
  uvm_analysis_imp_ls_cmd #(hostlink_obs, lanesim_scoreboard)      cmd_imp;
  uvm_analysis_imp_ls_rsp #(hostlink_obs, lanesim_scoreboard)      rsp_imp;
  uvm_analysis_imp_ls_cyc #(lanesim_cycle_obs, lanesim_scoreboard) cyc_imp;
  uvm_analysis_imp_ls_ref #(lanesim_ref_item, lanesim_scoreboard)  ref_imp;
  uvm_analysis_imp        #(lanesim_end, lanesim_scoreboard)       end_imp;
  uvm_analysis_imp_ls_stream #(cpu_obs, lanesim_scoreboard)       stream_imp;
  uvm_analysis_imp_ls_bus #(lanesim_bus_obs, lanesim_scoreboard)  bus_imp;
  lanesim_cfg cfg;

  localparam int N_K = 6;
  int unsigned  errs[N_K];               // mismatches per check
  int unsigned  shown[N_K];              // messages printed per check (cfg.max_msgs)
  longint unsigned cmp[N_K];             // comparisons made per check
  int unsigned  judged         = 0;
  int unsigned  cycles_cmp     = 0;      // simulated cycles compared (K2)
  int unsigned  check_ones     = 0;      // check-output bits read as 1
  logic [63:0]  bad_lanes      = '0;     // lanes with a K2 or K3 mismatch
  int unsigned  runs_cmp       = 0;      // compared runs judged

  lanesim_ref_item refs[int unsigned][$];   // per reference copy, its cycles in order
  logic [31:0]     values[int];             // the value at the end of each run, by index
  int unsigned     n_runs = 0;

  // the run now in the machine
  lanesim_expect cur;
  bit            ended;
  lanesim_cmd_t  want[$];                // compared: the commands, in order
  int unsigned   n_cmd;                  // commands seen
  int unsigned   takes = 0;              // words of the image taken since the last reset (stream monitor)
  logic [31:0]   first_word;             // the first word taken since the last reset
  logic [31:0]   sizes_seen;             // the second: the image's sizes word
  logic [31:0]   msizes;                 // the machine's sizes word (lanesim_plan::machine_sizes)
  int            pending[$];             // per result to come: -1 a RUN, else the READ's output bit, -2 unknown
  int unsigned   pend_step[$];
  int unsigned   n_run;                  // RUNs seen: the step
  int unsigned   n_cyc;                  // simulated cycles seen
  bit            loaded;
  lanesim_out_t  outs[$];                // compared: the reference's outputs at the end of each step

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cmd_imp = new("cmd_imp", this);
    rsp_imp = new("rsp_imp", this);
    cyc_imp = new("cyc_imp", this);
    stream_imp = new("stream_imp", this);
    bus_imp = new("bus_imp", this);
    ref_imp = new("ref_imp", this);
    end_imp = new("end_imp", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(lanesim_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "lanesim_cfg not set")
    msizes = lanesim_plan::machine_sizes(cfg.tiles);
  endfunction

  static function int unsigned ones64(logic [63:0] x);
    int unsigned n = 0;
    for (int i = 0; i < 64; i++) n += x[i];
    return n;
  endfunction

  static function int first_lane(logic [63:0] x);
    for (int i = 0; i < 64; i++) if (x[i]) return i;
    return -1;
  endfunction

  // One mismatch of check k. The first cfg.max_msgs of each check are printed.
  function void bad(int k, string msg);
    errs[k]++;
    if (k != 5) cmp[k]++;           // K5 counts its 4 comparisons per run in counts()
    if (shown[k] < cfg.max_msgs) begin
      shown[k]++;
      `uvm_error($sformatf("LS_K%0d", k), $sformatf("run %0d (%s): %s", cur == null ? -1 : cur.index,
                                                    cur == null ? "no run" : cur.what, msg))
    end
  endfunction

  // A row's physical place in tile t at bank `bank`, by the tile's rule with the image's ff_base.
  function int unsigned phys(int unsigned t, logic [AW-1:0] addr, bit nb, bit bank);
    bit in_ff = t < cur.plan.img.ff_base.size() && addr >= cur.plan.img.ff_base[t];
    return {addr[AW-1:1], addr[0] ^ (in_ff & (bank ^ nb))};
  endfunction

  // ---- The run ---------------------------------------------------------------------------------
  // A sequence states the run it is about to start; the machine is in reset. Returns its index.
  function int start_run(lanesim_expect e);
    if (cur != null && !ended && !cur.cut)
      `uvm_error("LS_K4", $sformatf("run %0d (%s): a new run started before its end", cur.index, cur.what))
    cur     = e;
    e.index = n_runs++;
    ended   = 1'b0;
    want.delete();
    pending.delete();
    pend_step.delete();
    outs.delete();
    n_cmd  = 0;
    n_run  = 0;
    n_cyc  = 0;
    loaded = 1'b0;
    if (e.compared) begin
      lanesim_ref_item r[$] = refs[e.copy];
      foreach (e.plan.total[s]) begin
        if (e.plan.total[s] > r.size())
          `uvm_fatal("LS_REF", $sformatf("reference copy %0d has %0d cycles, the plan %0d", e.copy, r.size(), e.plan.total[s]))
        outs.push_back(r[e.plan.total[s] - 1].out_bits);
      end
      e.plan.ends(outs);
      e.plan.commands(e.plan.end_step, want);
      e.pass      = e.plan.pass;
      e.code      = 4;
      e.detail    = e.plan.end_step;
      e.has_value = e.plan.pass;
      e.value     = e.plan.value;
      e.tiles     = 0;
    end
    return e.index;
  endfunction

  // A sequence gave up waiting: the run's end never came.
  function void timed_out(longint clocks);
    if (cur == null || ended || cur.cut) return;
    ended = 1'b1;
    judged++;
    bad(4, $sformatf("no end after %0d host clocks; expected %s", clocks, cur.convert2string()));
  endfunction

  // ---- The stream: words taken since the reset, for the sequences that cut a run -----------------
  function void write_ls_stream(cpu_obs o);
    if (!o.rst_n) takes = 0;
    else if (o.take) begin
      if (takes == 0) first_word = o.in_data;
      if (takes == 1) sizes_seen = o.in_data;
      takes++;
    end
  endfunction

  // ---- K0: the firmware's loads of SIZES ---------------------------------------------------------
  function void write_ls_bus(lanesim_bus_obs o);
    if (cur == null || o.store || o.regn != R_SIZES) return;
    if (o.rdata === msizes) cmp[0]++;
    else bad(0, $sformatf("the firmware read SIZES as %h, the machine's sizes word is %h (%s)", o.rdata, msizes,
                          o.convert2string()));
  endfunction

  // ---- K1, and the results to come -------------------------------------------------------------
  function void write_ls_cmd(hostlink_obs o);
    if (o.kind != hostlink_uvm_pkg::OBS_CMD || cur == null) return;
    if (o.c.op == CMD_RUN) n_run++;
    if (o.c.op == CMD_RUN || o.c.op == CMD_READ) begin
      int unsigned k = {o.c.tile, o.c.addr[ROWF_W-1:0]};
      pending.push_back(o.c.op == CMD_RUN ? -1 : cur.plan != null && cur.plan.img.out_bit.exists(k) ? cur.plan.img.out_bit[k] : -2);
      pend_step.push_back(n_run);
    end
    if (!cur.compared) begin
      n_cmd++;
      return;
    end
    if (n_cmd >= want.size())
      bad(1, $sformatf("an extra command after the plan's %0d: %s", want.size(), cmd_str(o.c)));
    else begin
      lanesim_cmd_t w = want[n_cmd];
      if (((o.c ^ w.c) & w.m) == '0) cmp[1]++;
      else
        bad(1, $sformatf("command %0d (%s, step %0d): got %s, expected %s", n_cmd, w.what, w.step,
                         cmd_str(o.c), cmd_str(w.c)));
    end
    n_cmd++;
  endfunction

  static function string cmd_str(cmd_t c);
    case (c.op)
      CMD_WRITE: return $sformatf("WRITE tile %0d field %03h data %016h", c.tile, c.addr[ROWF_W-1:0], c.data[63:0]);
      CMD_RUN:   return $sformatf("RUN %0d", c.data[31:0]);
      CMD_READ:  return $sformatf("READ tile %0d field %03h", c.tile, c.addr[ROWF_W-1:0]);
      default:   return $sformatf("LOAD kind %0d tile %0d addr %0d word %h", c.addr[ADDR_W-1:LADDR_W], c.tile, c.addr[LADDR_W-1:0], c.data);
    endcase
  endfunction

  // ---- K3 --------------------------------------------------------------------------------------
  function void write_ls_rsp(hostlink_obs o);
    int          b;
    int unsigned s;
    if (o.kind != hostlink_uvm_pkg::OBS_RSP || cur == null) return;
    if (pending.size() == 0) begin
      if (cur.compared) bad(3, $sformatf("a result no command asked for: %h", o.value));
      return;
    end
    b = pending.pop_front();
    s = pend_step.pop_front();
    if (b >= 0 && b < N_OUT && cur.plan != null && cur.plan.img.out_check[b]) check_ones += ones64(o.value);
    if (!cur.compared || s == 0 || s > outs.size()) return;
    if (b == -1) begin
      logic [63:0] w = {32'b0, 32'(cur.plan.total[s - 1])};
      if (o.value === w) cmp[3]++;
      else
        bad(3, $sformatf("RUN of step %0d: error %0b cycles %0d, expected error 0 cycles %0d",
                         s, o.value[32], o.value[31:0], cur.plan.total[s - 1]));
    end else if (b >= 0 && b < N_OUT) begin
      logic [63:0] w = outs[s - 1][b];
      if (o.value === w) cmp[3]++;
      else begin
        logic [63:0] d = o.value ^ w;
        bad_lanes |= d;
        bad(3, $sformatf("READ of output %s (tile %0d field %03h), step %0d, simulated cycle %0d: lanes %0d differ, first lane %0d: got %0b, expected %0b; row %h, expected %h",
                         out_bit_name(b), OUT_TILE[b], OUT_FIELD[b], s, cur.plan.total[s - 1] - 1, ones64(d),
                         first_lane(d), o.value[first_lane(d)], w[first_lane(d)], o.value, w));
      end
    end else
      bad(3, $sformatf("a READ of a row that is no output, step %0d: %h", s, o.value));
  endfunction

  // ---- K0 and K2 -------------------------------------------------------------------------------
  function void write_ls_cyc(lanesim_cycle_obs o);
    if (cur == null || !cur.compared || o.kind == CYC_RESET || o.kind == CYC_START) return;
    if (o.kind == CYC_LOAD) check_load(o);
    else                    check_rows(o);
  endfunction

  function void check_load(lanesim_cycle_obs o);
    lanesim_image img = cur.plan.img;
    loaded = 1'b1;
    foreach (img.prog[t]) begin
      if (t >= o.prog.size()) begin
        bad(0, $sformatf("tile %0d of the image is not in the machine", t));
        continue;
      end
      foreach (img.prog[t][i])
        if (o.prog[t][i] === img.prog[t][i]) cmp[0]++;
        else
          bad(0, $sformatf("tile %0d program word %0d: %h, the image has %h", t, i, o.prog[t][i], img.prog[t][i]));
      if (o.ff_base[t] === AW'(img.ff_base[t])) cmp[0]++;
      else
        bad(0, $sformatf("tile %0d cfg_ff_base %0d, the image has %0d", t, o.ff_base[t], img.ff_base[t]));
    end
    foreach (img.xchg[i])
      if (o.xchg[i] === img.xchg[i][XW-1:0]) cmp[0]++;
      else
        bad(0, $sformatf("exchange entry %0d: %h, the image has %h", i, o.xchg[i], img.xchg[i][XW-1:0]));
    if (o.xchg_len === XLW'(img.xchg.size())) cmp[0]++;
    else
      bad(0, $sformatf("exchange length %0d, the image has %0d", o.xchg_len, img.xchg.size()));
  endfunction

  function void check_rows(lanesim_cycle_obs o);
    lanesim_ref_item r;
    logic [63:0]     ff[NFF];
    bit              bank = o.cyc[0];
    int unsigned     last = cur.plan.total[cur.plan.end_step - 1];
    n_cyc = o.cyc;
    if (o.cyc > last || o.cyc > refs[cur.copy].size() || refs[cur.copy].size() == 0) return;   // K5 counts it
    if (o.cyc == 0) begin
      r  = refs[cur.copy][0];
      ff = r.ff_pre;
    end else begin
      r  = refs[cur.copy][o.cyc - 1];
      ff = r.ff_post;
      cycles_cmp++;
    end
    for (int k = 0; k < N_FF; k++)
      if (FF_CMP[k]) row(o, FF_TILE[k], phys(FF_TILE[k], AW'(FF_ROW[k]), 1'b0, bank), ff[k],
                         $sformatf("flip-flop %s", ff_name(k)));
    for (int i = 0; i < N_MBOX; i++)
      if (FF_CMP[MBOX_FF[i]]) row(o, MBOX_TILE[i], MBOX_ROW[i], ff[MBOX_FF[i]],
                                  $sformatf("mailbox of flip-flop %s", ff_name(MBOX_FF[i])));
    if (o.cyc > 0)
      for (int b = 0; b < N_OUT; b++)
        row(o, OUT_TILE[b], phys(OUT_TILE[b], OUT_FIELD[b][AW-1:0], OUT_FIELD[b][AW], bank), r.out_bits[b],
            $sformatf("output %s", out_bit_name(b)));
  endfunction

  function void row(lanesim_cycle_obs o, int unsigned t, int unsigned p, logic [63:0] w, string what);
    int unsigned k = t * ROWS + p;
    logic [63:0] got = o.rows.exists(k) ? o.rows[k] : 'x;
    if (got === w) cmp[2]++;
    else begin
      logic [63:0] d = got ^ w;
      int          l = first_lane(d);
      bad_lanes |= d;
      bad(2, $sformatf("%s, tile %0d row %0d, after simulated cycle %0d (step %0d): %0d lanes differ, first lane %0d: got %0b, expected %0b; row %h, expected %h",
                       what, t, p, o.cyc, step_of(o.cyc), ones64(d), l, l >= 0 ? got[l] : 1'bx,
                       l >= 0 ? w[l] : 1'bx, got, w));
    end
  endfunction

  // The step a simulated cycle belongs to (cycle 0: before the first).
  function int unsigned step_of(int unsigned c);
    foreach (cur.plan.total[s]) if (c <= cur.plan.total[s]) return s + 1;
    return cur.plan.total.size();
  endfunction

  // ---- The reference ---------------------------------------------------------------------------
  function void write_ls_ref(lanesim_ref_item it);
    refs[it.copy].push_back(it);
  endfunction

  // ---- K4 and K5 -------------------------------------------------------------------------------
  function void write(lanesim_end got);
    lanesim_expect e = cur;
    string         why = "";
    if (e == null || ended) begin
      bad(4, $sformatf("an end no run expected: %s", got.convert2string()));
      return;
    end
    if (e.cut) begin
      `uvm_info("LS_END", $sformatf("run %0d (%s): ended before the reset that cuts it: %s", e.index, e.what,
                                    got.convert2string()), UVM_LOW)
      return;
    end
    ended = 1'b1;
    judged++;
    values[e.index] = got.value;
    if (e.fault)                       why = got.fault && !got.done ? "" : "no fault, or done with it";
    else if (!got.done)                why = "no done";
    else if (got.fault)                why = "fault";
    else if (got.pass == got.fail)     why = "pass and fail equal";
    else if (e.pass && !got.pass)      why = $sformatf("fail, code %0d detail %0d", got.value[31:28], got.value[27:0]);
    else if (!e.pass && got.pass)      why = "pass";
    else if (!e.pass && got.value[31:28] != e.code)
      why = $sformatf("code %0d detail %0d", got.value[31:28], got.value[27:0]);
    else if (!e.pass && e.detail >= 0 && got.value[27:0] != e.detail)
      why = $sformatf("detail %0d", got.value[27:0]);
    else if (e.pass && e.has_value && got.value !== e.value)
      why = $sformatf("value %h", got.value);
    else if (e.same_as >= 0 && got.value !== values[e.same_as])
      why = $sformatf("value %h, run %0d had %h", got.value, e.same_as, values[e.same_as]);
    else if (e.differs_from >= 0 && got.value === values[e.differs_from])
      why = $sformatf("value %h, the same as run %0d", got.value, e.differs_from);
    else if (e.tiles >= 0 && got.tile_error !== MAX_TILES'(e.tiles))
      why = $sformatf("tiles in error %b", got.tile_error);
    if (why != "")
      bad(4, $sformatf("%s; expected %s. Pins: %s", why, e.convert2string(), got.convert2string()));
    else begin
      cmp[4]++;
      `uvm_info("LS_END", $sformatf("run %0d (%s): as expected (%s). Pins: %s", e.index, e.what,
                                    e.convert2string(), got.convert2string()), UVM_LOW)
    end
    accept_rule(got);
    if (!e.pass && e.code == 1 && (e.detail == 1 || e.detail == 2)) begin
      if (n_cmd == 0) cmp[1]++;
      else bad(1, $sformatf("%0d commands before the image was refused; the firmware sends none before its first LOAD", n_cmd));
    end
    if (e.compared) counts();
  endfunction

  // K4: the accept rule. Once the stream monitor has seen the mark and the sizes word of an image
  // the firmware read, the end is code 1, detail 2 exactly when the plan model's rule refuses that
  // word on this machine.
  function void accept_rule(lanesim_end got);
    bit refused, must;
    if (takes < 2 || first_word !== IMG_MARK || !got.done || got.fault) return;
    refused = got.fail && !got.pass && got.value[31:28] == 1 && got.value[27:0] == 2;
    must    = lanesim_plan::bad_sizes(sizes_seen, msizes) != 0;
    if (refused == must) cmp[4]++;
    else bad(4, $sformatf("sizes word %h on a machine of %h: the rule %s it, the firmware %s it (%s)", sizes_seen,
                          msizes, must ? string'("refuses") : string'("takes"), refused ? string'("refused") : string'("took"),
                          got.convert2string()));
  endfunction

  function void counts();
    int unsigned last = cur.plan.total[cur.plan.end_step - 1];
    runs_cmp++;
    if (!loaded) bad(5, "no load seen at the first start");
    if (n_cyc != last) bad(5, $sformatf("%0d simulated cycles, the plan has %0d to step %0d", n_cyc, last, cur.plan.end_step));
    if (n_cmd < want.size())
      bad(5, $sformatf("%0d of %0d commands; the first missing: %s (%s, step %0d)", n_cmd, want.size(),
                       cmd_str(want[n_cmd].c), want[n_cmd].what, want[n_cmd].step));
    if (pending.size() != 0) bad(5, $sformatf("%0d results never taken", pending.size()));
    cmp[5] += 4;
  endfunction

  function void report_phase(uvm_phase phase);
    int unsigned total = 0;
    string       by    = "";
    if (cur != null && !ended && !cur.cut) begin
      judged++;
      bad(4, "the test ended before the run's end came");
    end
    for (int k = 0; k < N_K; k++) begin
      total += errs[k];
      by = {by, $sformatf("%sK%0d %0d of %0d", k == 0 ? "" : ", ", k, errs[k], cmp[k])};
    end
    `uvm_info("SB", $sformatf("simulated cycles  %0d compared, in %0d compared runs", cycles_cmp, runs_cmp), UVM_NONE)
    `uvm_info("SB", $sformatf("lanes passed  %0d / 64", runs_cmp == 0 ? 0 : 64 - ones64(bad_lanes)), UVM_NONE)
    `uvm_info("SB", $sformatf("by check, wrong of compared: %s", by), UVM_NONE)
    `uvm_info("SB", $sformatf("mismatches  %0d", total), UVM_NONE)
    `uvm_info("SB", $sformatf("check failures  %0d", check_ones), UVM_NONE)
    `uvm_info("SB", $sformatf("judged  %0d", judged), UVM_NONE)
  endfunction
endclass
