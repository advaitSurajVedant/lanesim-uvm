// Scoreboard: from the commands the host got taken, predicts every action on the cluster's ports
// and every result, in order, and compares them with what the monitors saw.
//
//   command taken    -> the port action it must cause: LOAD on the load port, WRITE or READ on
//                       the row port, RUN of N as up to N starts. Queued in exp_port.
//   port action seen -> must be the head of exp_port, field by field. It is then applied to a
//                       reference of the cluster written from src/components/cluster/README.md (rows, load
//                       words, error, cycles). A READ queues its row as the result it must give.
//                       A start counts a cycle; the RUN stays at the head until its N-th start,
//                       or until the reference's error is high after a start, and then queues
//                       {31'b0, error, cycles}. A RUN of N = 0 queues that result as soon as it
//                       reaches the head: it has no port action.
//   result taken     -> must be the head of exp_rsp.
//   reset            -> both queues are flushed (queued commands and results are gone, as the
//                       specification says). error of the reference restarts at 0 and cycles at
//                       cfg.cycles_at_reset (0 by default) if the reset reaches the cluster
//                       (cfg.cluster_reset).
//
// The reference's error also goes high at a start whose cycles count is in cfg.err_cycles, the
// knob that makes the cluster model's error go high in that run.
//
// So no word may be lost, repeated or reordered on either path. At the end, anything still
// expected counts as lost, and the reference's rows and load words must equal the cluster
// model's (the cluster model compare).
class hostlink_scoreboard extends uvm_component;
  `uvm_component_utils(hostlink_scoreboard)
  uvm_analysis_imp #(hostlink_obs, hostlink_scoreboard) imp;
  hostlink_cfg           cfg;
  hostlink_cluster_model model;            // set by the env, for the compare at the end

  typedef struct {
    hostlink_obs want;                      // the port action
    realtime     t;                         // when its command was taken
    bit          run;                       // a RUN: want is a start, left of them still to come
    int unsigned left;
  } exp_port_t;
  typedef struct {
    logic [63:0] value;
    cmd_op_e     op;
    realtime     t;
  } exp_rsp_t;

  exp_port_t   exp_port[$];
  exp_rsp_t    exp_rsp[$];

  // the reference cluster
  logic [63:0] ref_rows  [int];
  logic [DATA_W-1:0] ref_loads [int];
  bit          ref_error  = 1'b0;
  logic [31:0] ref_cycles = '0;

  // counts
  int unsigned cmds = 0, actions = 0, results = 0, runs = 0, resets = 0;
  int unsigned flushed_port = 0, flushed_rsp = 0;
  int unsigned bad_port = 0, bad_rsp = 0, lost_port = 0, lost_rsp = 0, bad_state = 0;
  // READs the cluster has not answered yet; at a reset that does not reach the cluster they
  // become stale, and their answers, which the link must ignore, are counted when they come
  // after the release
  int unsigned rd_out = 0, stale = 0, late_answers = 0;
  longint unsigned progress = 0;           // commands, port actions, results, resets; the watchdog reads it
  int unsigned messages = 0, max_messages = 20;

  // latency, command taken to result taken, in host clocks (only while lat_on)
  bit          lat_on = 1'b1;
  real         lat_min [2], lat_max [2], lat_sum [2];
  int unsigned lat_n [2];

  function new(string name, uvm_component parent);
    super.new(name, parent);
    imp = new("imp", this);
    foreach (lat_n[i]) begin
      lat_n[i] = 0; lat_sum[i] = 0.0; lat_min[i] = 1.0e9; lat_max[i] = 0.0;
    end
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "hostlink_cfg not set")
  endfunction

  // the cluster model starts its count from the knob at time 0 too
  function void start_of_simulation_phase(uvm_phase phase);
    ref_cycles = cfg.cycles_at_reset;
  endfunction

  function void err(string id, string msg);
    if (messages++ < max_messages) `uvm_error(id, msg)
  endfunction

  // words still expected on either path
  function int unsigned outstanding();
    return exp_port.size() + exp_rsp.size();
  endfunction

  // The port action a command must cause (src/components/cluster/README.md, Interface and Loading).
  function hostlink_obs port_action(cmd_t c);
    hostlink_obs o = hostlink_obs::type_id::create("want");
    o.sel = '0; o.tile = '0; o.addr = '0; o.data = '0;
    case (c.op)
      CMD_LOAD:  begin o.kind = OBS_LOAD;  o.sel = c.addr[ADDR_W-1:LADDR_W]; o.tile = c.tile;
                       o.addr = ADDR_W'(c.addr[LADDR_W-1:0]); o.data = c.data; end
      CMD_WRITE: begin o.kind = OBS_WRITE; o.tile = c.tile; o.addr = ADDR_W'(c.addr[ROWF_W-1:0]);
                       o.data = DATA_W'(c.data[63:0]); end
      CMD_READ:  begin o.kind = OBS_READ;  o.tile = c.tile; o.addr = ADDR_W'(c.addr[ROWF_W-1:0]); end
      default:         o.kind = OBS_START;
    endcase
    return o;
  endfunction

  function bit same_action(hostlink_obs a, hostlink_obs b);
    return a.kind == b.kind && a.sel === b.sel && a.tile === b.tile && a.addr === b.addr &&
           a.data === b.data;
  endfunction

  function void write(hostlink_obs o);
    if (o.kind inside {OBS_CMD, OBS_LOAD, OBS_WRITE, OBS_READ, OBS_START, OBS_RSP, OBS_RESET}) progress++;
    case (o.kind)
      OBS_CMD: begin
        exp_port_t e;
        cmds++;
        e.want = port_action(o.c);
        e.t    = o.t;
        e.run  = o.c.op == CMD_RUN;
        e.left = e.run ? o.c.data[31:0] : 0;
        exp_port.push_back(e);
        settle();
      end
      OBS_LOAD, OBS_WRITE, OBS_READ, OBS_START: begin
        if (o.kind == OBS_READ) rd_out++;
        on_action(o);
      end
      OBS_RDATA:
        if (stale > 0) begin
          stale--;
          late_answers += o.len;
        end else if (rd_out > 0) rd_out--;
      OBS_RSP:   on_result(o);
      OBS_RESET: begin
        resets++;
        flushed_port += exp_port.size();
        flushed_rsp  += exp_rsp.size();
        exp_port.delete();
        exp_rsp.delete();
        if (cfg.cluster_reset) begin
          ref_error  = 1'b0;
          ref_cycles = cfg.cycles_at_reset;
        end else begin
          stale += rd_out;
        end
        rd_out = 0;
      end
      default: ;
    endcase
  endfunction

  // A RUN ends: its result is the reference's error and cycles now.
  function void run_result(realtime t);
    exp_rsp_t r;
    r.t     = t;
    r.op    = CMD_RUN;
    r.value = {31'b0, ref_error, ref_cycles};
    exp_rsp.push_back(r);
  endfunction

  // A RUN of N = 0 at the head has no port action: it gives its result now.
  function void settle();
    while (exp_port.size() > 0 && exp_port[0].run && exp_port[0].left == 0) begin
      run_result(exp_port[0].t);
      void'(exp_port.pop_front());
    end
  endfunction

  function void on_action(hostlink_obs o);
    actions++;
    if (exp_port.size() == 0) begin
      bad_port++;
      err("MISMATCH", $sformatf("the cluster saw %s with no command left to cause it", o.port_str()));
      apply(o, o.t, 1'b0);
    end else if (!same_action(o, exp_port[0].want)) begin
      exp_port_t e = exp_port.pop_front();
      bad_port++;
      err("MISMATCH", $sformatf("the cluster saw %s; the next command asks for %s",
                                o.port_str(), e.run ? $sformatf("START (RUN, %0d left)", e.left)
                                                    : e.want.port_str()));
      apply(o, e.t, 1'b0);
    end else if (exp_port[0].run) begin
      apply(o, exp_port[0].t, 1'b1);
      exp_port[0].left--;
      if (exp_port[0].left == 0 || ref_error) begin
        run_result(exp_port[0].t);
        void'(exp_port.pop_front());
      end
    end else begin
      exp_port_t e = exp_port.pop_front();
      apply(o, e.t, 1'b1);
    end
    settle();
  endfunction

  // The reference cluster follows what the cluster really saw (src/components/cluster/README.md, Errors). A READ
  // that belongs to its command queues its row as the result.
  function void apply(hostlink_obs o, realtime t, bit expected);
    exp_rsp_t r;
    r.t = t;
    case (o.kind)
      OBS_LOAD:
        if (hostlink_cluster_model::load_names_tile(o.sel) && o.tile >= cfg.tiles) ref_error = 1'b1;
        else ref_loads[hostlink_cluster_model::load_key(o.sel, o.tile, o.addr[LADDR_W-1:0])] = o.data;
      OBS_WRITE:
        if (o.tile >= cfg.tiles) ref_error = 1'b1;
        else ref_rows[{o.tile, o.addr[ROWF_W-1:0]}] = o.data[63:0];
      OBS_READ: begin
        r.op    = CMD_READ;
        r.value = '0;
        if (o.tile >= cfg.tiles) ref_error = 1'b1;
        else if (ref_rows.exists({o.tile, o.addr[ROWF_W-1:0]})) r.value = ref_rows[{o.tile, o.addr[ROWF_W-1:0]}];
        if (expected) exp_rsp.push_back(r);
      end
      default: begin                        // start
        ref_cycles++;
        if (ref_cycles inside {cfg.err_cycles}) ref_error = 1'b1;
      end
    endcase
  endfunction

  function void on_result(hostlink_obs o);
    results++;
    if (exp_rsp.size() == 0) begin
      bad_rsp++;
      err("MISMATCH", $sformatf("the host got result %h with no READ or RUN waiting for one", o.value));
      return;
    end
    begin
      exp_rsp_t e = exp_rsp.pop_front();
      int k = (e.op == CMD_READ) ? 0 : 1;
      if (e.op == CMD_RUN) runs++;
      if (o.value !== e.value) begin
        bad_rsp++;
        err("MISMATCH", $sformatf("the host got result %h for a %s; expected %h", o.value,
                                  e.op == CMD_RUN ? "RUN" : "READ", e.value));
      end
      if (lat_on) begin
        real c = (o.t - e.t) / cfg.vif.host_ns;
        lat_n[k]++;
        lat_sum[k] += c;
        if (c < lat_min[k]) lat_min[k] = c;
        if (c > lat_max[k]) lat_max[k] = c;
      end
    end
  endfunction

  function void reset_latency();
    foreach (lat_n[i]) begin
      lat_n[i] = 0; lat_sum[i] = 0.0; lat_min[i] = 1.0e9; lat_max[i] = 0.0;
    end
  endfunction

  function string lat_str(int k);
    if (lat_n[k] == 0) return "-";
    return $sformatf("%0.1f / %0.1f / %0.1f", lat_min[k], lat_sum[k] / lat_n[k], lat_max[k]);
  endfunction

  function void check_phase(uvm_phase phase);
    lost_port = exp_port.size();
    lost_rsp  = exp_rsp.size();
    if (lost_port > 0)
      err("MISMATCH", $sformatf("%0d command(s) never reached the cluster, first: %s", lost_port,
                                exp_port[0].want.port_str()));
    if (lost_rsp > 0)
      err("MISMATCH", $sformatf("%0d result(s) never reached the host", lost_rsp));
    // the cluster model compare: what the cluster holds is what the commands put there
    if (model != null) begin
      foreach (ref_rows[k])
        if (!model.rows.exists(k) || model.rows[k] !== ref_rows[k]) bad_state++;
      foreach (model.rows[k]) if (!ref_rows.exists(k)) bad_state++;
      foreach (ref_loads[k])
        if (!model.loads.exists(k) || model.loads[k] !== ref_loads[k]) bad_state++;
      foreach (model.loads[k]) if (!ref_loads.exists(k)) bad_state++;
      if (bad_state > 0)
        err("MISMATCH", $sformatf("%0d row(s) or load word(s) in the cluster model differ from the reference",
                                  bad_state));
    end
  endfunction

  function void report_phase(uvm_phase phase);
    int unsigned mism  = bad_port + bad_rsp + lost_port + lost_rsp + bad_state;
    int unsigned paths = (bad_port + lost_port == 0) + (bad_rsp + lost_rsp + bad_state == 0);
    `uvm_info("SCOREBOARD", $sformatf({"\n",
      "  commands taken     %0d\n",
      "  port actions       %0d   wrong or extra %0d, never seen %0d\n",
      "  results            %0d   wrong or extra %0d, never seen %0d\n",
      "  cluster state      %0d rows and load words, %0d differ from the reference\n",
      "  resets             %0d   flushed %0d commands and %0d results\n",
      "  late answers       %0d   <- answers to READs from before a reset, after its release (ignored)\n",
      "  latency READ       %s host clocks (min / mean / max), %0d results\n",
      "  latency RUN        %s host clocks (min / mean / max), %0d results\n",
      "  simulated cycles   %0d   <- RUN results checked\n",
      "  mismatches         %0d   <- wrong, extra or lost port actions and results, state differences\n",
      "  check failures     %0d   <- protocol breaks the cluster model saw\n",
      "  lanes passed       %0d / 2   <- paths with no mismatch: commands to the cluster, results to the host"},
      cmds, actions, bad_port, lost_port, results, bad_rsp, lost_rsp, ref_rows.size() + ref_loads.size(),
      bad_state, resets, flushed_port, flushed_rsp, late_answers, lat_str(0), lat_n[0], lat_str(1), lat_n[1],
      runs, mism, model == null ? 0 : model.check_failures, paths), UVM_NONE)
    if (runs == 0) `uvm_error("SCOREBOARD", "no RUN result was checked")
  endfunction
endclass
