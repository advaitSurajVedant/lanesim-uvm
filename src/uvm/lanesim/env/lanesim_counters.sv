// Counters, from the passive command and result monitors on the wires between hostlink_regs and
// the hostlink. They judge nothing. They print `simulated cycles` (the sum of the N of every RUN
// taken), and with cfg.counters a table: for every output bit, the lanes read as 0 and as 1; for
// input bits 0 and 1, the lanes and the steps with each of their 4 values.
//
// The firmware's WRITEs after a reset are first the image's n_init starting rows, then the input
// rows of each step (src/fw/README.md). Results come in the order of the RUNs and READs.
`uvm_analysis_imp_decl(_ls_cmd)
`uvm_analysis_imp_decl(_ls_rsp)

class lanesim_counters extends uvm_component;
  `uvm_component_utils(lanesim_counters)
  uvm_analysis_imp_ls_cmd #(hostlink_obs, lanesim_counters) cmd_imp;
  uvm_analysis_imp_ls_rsp #(hostlink_obs, lanesim_counters) rsp_imp;
  lanesim_cfg cfg;

  longint unsigned cycles = 0;           // simulated cycles: the N of every RUN taken
  longint unsigned runs   = 0;
  int unsigned     writes = 0;           // WRITEs since the reset
  int              pending[$];           // per result to come: -1 a RUN, else the READ's output bit
  logic [63:0]     in01[2];              // input bits 0 and 1 in this step
  longint unsigned lanes01[4];           // lanes with {bit 1, bit 0} = index, over every step
  longint unsigned steps01[4];           // steps with at least one such lane
  longint unsigned zeros[$], ones[$];    // per output bit

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cmd_imp = new("cmd_imp", this);
    rsp_imp = new("rsp_imp", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(lanesim_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "lanesim_cfg not set")
  endfunction

  static function int unsigned ones64(logic [63:0] x);
    int unsigned n = 0;
    for (int i = 0; i < 64; i++) n += x[i];
    return n;
  endfunction

  function void write_ls_cmd(hostlink_obs o);
    int unsigned k;
    if (o.kind == hostlink_uvm_pkg::OBS_RESET) begin
      writes = 0;
      pending.delete();
      in01 = '{default: '0};
      return;
    end
    if (o.kind != hostlink_uvm_pkg::OBS_CMD) return;
    k = {o.c.tile, o.c.addr[10:0]};
    case (o.c.op)
      CMD_WRITE: begin
        writes++;
        if (cfg.img != null && writes > cfg.img.n_init && cfg.img.in_bit.exists(k) && cfg.img.in_bit[k] < 2)
          in01[cfg.img.in_bit[k]] = o.c.data[63:0];
      end
      CMD_RUN: begin
        cycles += o.c.data[31:0];
        runs++;
        pending.push_back(-1);
        for (int v = 0; v < 4; v++) begin
          logic [63:0] m = (v[0] ? in01[0] : ~in01[0]) & (v[1] ? in01[1] : ~in01[1]);
          lanes01[v] += ones64(m);
          if (m != 0) steps01[v]++;
        end
      end
      CMD_READ: pending.push_back(cfg.img != null && cfg.img.out_bit.exists(k) ? cfg.img.out_bit[k] : -2);
      default: ;
    endcase
  endfunction

  function void write_ls_rsp(hostlink_obs o);
    int b;
    if (o.kind != hostlink_uvm_pkg::OBS_RSP || pending.size() == 0) return;
    b = pending.pop_front();
    if (b < 0) return;
    while (zeros.size() <= b) begin zeros.push_back(0); ones.push_back(0); end
    ones[b]  += ones64(o.value);
    zeros[b] += 64 - ones64(o.value);
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COUNT", $sformatf("simulated cycles  %0d in %0d RUNs", cycles, runs), UVM_NONE)
    if (!cfg.counters) return;
    foreach (ones[b])
      `uvm_info("COUNT", $sformatf("output bit %0d%s: lanes read as 0: %0d, as 1: %0d", b,
                                   cfg.img != null && b < cfg.img.out_check.size() && cfg.img.out_check[b] ? " (check)" : "",
                                   zeros[b], ones[b]), UVM_NONE)
    for (int v = 0; v < 4; v++)
      `uvm_info("COUNT", $sformatf("input bits 1, 0 = %0d%0d: %0d lanes in %0d steps", v[1], v[0],
                                   lanes01[v], steps01[v]), UVM_NONE)
  endfunction
endclass
