// Coverage (src/uvm/README.md, Machine, Coverage model): subscribers on the monitors. It judges
// nothing. Each group is a list of named bins, hit or not; a group's coverage is the share of its
// bins hit, and the coverage is the mean of the 7 groups. Bins that only a design with a planted
// bug can hit (code 4, any check output read as 1) are required only on such a design (accbug2).
// Prints `coverage  x%` for tools/regress.py and the bins not hit.
`uvm_analysis_imp_decl(_cv_cmd)
`uvm_analysis_imp_decl(_cv_rsp)
`uvm_analysis_imp_decl(_cv_stream)
`uvm_analysis_imp_decl(_cv_end)
`uvm_analysis_imp_decl(_cv_cyc)

class lanesim_cov_group;
  string name;
  string bin_name[$];
  bit    hit[$];
  bit    need[$];

  function new(string n);
    name = n;
  endfunction

  function void add(string b, bit required = 1'b1);
    bin_name.push_back(b);
    hit.push_back(1'b0);
    need.push_back(required);
  endfunction

  function void sample(int k);
    if (k >= 0 && k < hit.size()) hit[k] = 1'b1;
  endfunction

  function real coverage();
    int n = 0, h = 0;
    foreach (hit[k]) if (need[k]) begin n++; h += hit[k]; end
    return n == 0 ? 100.0 : 100.0 * h / n;
  endfunction

  function string missing();
    string s = "";
    foreach (hit[k]) if (need[k] && !hit[k]) s = {s, " ", name, ".", bin_name[k]};
    return s;
  endfunction
endclass

class lanesim_coverage extends uvm_component;
  `uvm_component_utils(lanesim_coverage)
  uvm_analysis_imp_cv_cmd    #(hostlink_obs, lanesim_coverage)      cmd_imp;
  uvm_analysis_imp_cv_rsp    #(hostlink_obs, lanesim_coverage)      rsp_imp;
  uvm_analysis_imp_cv_stream #(cpu_obs, lanesim_coverage)           stream_imp;
  uvm_analysis_imp_cv_end    #(lanesim_end, lanesim_coverage)       end_imp;
  uvm_analysis_imp_cv_cyc    #(lanesim_cycle_obs, lanesim_coverage) cyc_imp;
  lanesim_cfg cfg;
  bit         design_bug;                // the build's design has a planted bug: accbug2

  lanesim_cov_group cg_run_n, cg_gap, cg_end, cg_reset, cg_outputs, cg_rst_en, cg_mailbox;
  lanesim_cov_group groups[$];

  // what the monitors showed since the last reset
  int          pending[$];               // per result to come: -1 a RUN, else the READ's output bit
  bit          any_run;                  // a RUN since the reset
  bit          last_load;                // the last command was a LOAD
  int unsigned writes;                   // WRITEs since the reset
  logic [63:0] in01[2];                  // input bits 0 and 1 in this step
  int unsigned gap;                      // clocks with in_valid low since the last word taken
  bit          took;                     // a word taken since the reset
  int unsigned takes = 0;                // words taken since the reset (read by lanesim_reset_vseq)
  logic [63:0] mbox_prev[$];
  int unsigned mbox_cyc = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    cmd_imp    = new("cmd_imp", this);
    rsp_imp    = new("rsp_imp", this);
    stream_imp = new("stream_imp", this);
    end_imp    = new("end_imp", this);
    cyc_imp    = new("cyc_imp", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(lanesim_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "lanesim_cfg not set")
    design_bug = cfg.dname == "accbug2";
    cg_run_n   = new("cg_run_n");
    cg_run_n.add("n1"); cg_run_n.add("n2_9"); cg_run_n.add("n10_99"); cg_run_n.add("n100_up");
    cg_gap     = new("cg_gap");
    cg_gap.add("gap0"); cg_gap.add("gap1_5"); cg_gap.add("gap6_up");
    cg_end     = new("cg_end");
    cg_end.add("pass"); cg_end.add("code1"); cg_end.add("code2"); cg_end.add("code3");
    cg_end.add("code4", design_bug);
    cg_reset   = new("cg_reset");
    cg_reset.add("stream"); cg_reset.add("load"); cg_reset.add("run_in_flight"); cg_reset.add("reads_in_flight");
    cg_outputs = new("cg_outputs");
    // per output bit, read as 0 and as 1 in some lane; a check output only as 0, and the last bin
    // is any check output read as 1, which only a design with a bug can show
    for (int b = 0; b < N_OUT; b++) begin
      cg_outputs.add({out_bit_name(b), "_0"});
      cg_outputs.add({out_bit_name(b), "_1"}, !out_bit_is_check(b));
    end
    cg_outputs.add("a_check_1", design_bug);
    cg_rst_en  = new("cg_rst_en");
    for (int v = 0; v < 4; v++)
      cg_rst_en.add($sformatf("%s%0d_%s%0d", in_bit_name(0), v[0], in_bit_name(1), v[1]));
    cg_mailbox = new("cg_mailbox");
    cg_mailbox.add("changed", N_MBOX > 0);
    groups = '{cg_run_n, cg_gap, cg_end, cg_reset, cg_outputs, cg_rst_en, cg_mailbox};
  endfunction

  // ---- Command and result monitors: N, reset, inputs 0 and 1, outputs ----------------------------
  function void write_cv_cmd(hostlink_obs o);
    if (o.kind == hostlink_uvm_pkg::OBS_RESET) begin
      if (pending.size() > 0 && pending[0] >= 0)  cg_reset.sample(3);
      else if (pending.size() > 0)                cg_reset.sample(2);
      else if (!any_run && last_load)             cg_reset.sample(1);
      else                                        cg_reset.sample(0);
      pending.delete();
      any_run   = 1'b0;
      last_load = 1'b0;
      writes    = 0;
      in01      = '{default: '0};
      return;
    end
    if (o.kind != hostlink_uvm_pkg::OBS_CMD) return;
    last_load = o.c.op == CMD_LOAD;
    case (o.c.op)
      CMD_WRITE: begin
        int b = lanesim_plan::in_bit_of({o.c.tile, o.c.addr[10:0]});
        writes++;
        if (cfg.img != null && writes > cfg.img.n_init && b >= 0 && b < 2) in01[b] = o.c.data[63:0];
      end
      CMD_RUN: begin
        int unsigned n = o.c.data[31:0];
        any_run = 1'b1;
        pending.push_back(-1);
        cg_run_n.sample(n <= 1 ? 0 : n <= 9 ? 1 : n <= 99 ? 2 : 3);
        for (int v = 0; v < 4; v++)
          if (((v[0] ? in01[0] : ~in01[0]) & (v[1] ? in01[1] : ~in01[1])) != 0) cg_rst_en.sample(v);
      end
      CMD_READ: begin
        int unsigned k = {o.c.tile, o.c.addr[10:0]};
        pending.push_back(cfg.img != null && cfg.img.out_bit.exists(k) ? cfg.img.out_bit[k] : -2);
      end
      default: ;
    endcase
  endfunction

  function void write_cv_rsp(hostlink_obs o);
    int b;
    if (o.kind != hostlink_uvm_pkg::OBS_RSP || pending.size() == 0) return;
    b = pending.pop_front();
    if (b < 0 || b >= N_OUT) return;
    if (o.value != '1) cg_outputs.sample(2 * b);
    if (o.value != '0) cg_outputs.sample(out_bit_is_check(b) ? 2 * N_OUT : 2 * b + 1);
  endfunction

  // ---- Stream monitor: the gap before every word taken --------------------------------------------
  function void write_cv_stream(cpu_obs o);
    if (!o.rst_n) begin
      gap   = 0;
      took  = 1'b0;
      takes = 0;
      return;
    end
    if (o.take) begin
      if (took) cg_gap.sample(gap == 0 ? 0 : gap <= 5 ? 1 : 2);
      took = 1'b1;
      takes++;
      gap  = 0;
    end else if (!o.in_valid) gap++;
  endfunction

  // ---- Pin monitor: the end --------------------------------------------------------------------
  function void write_cv_end(lanesim_end e);
    if (!e.done || e.fault) return;
    if (e.pass && !e.fail) cg_end.sample(0);
    else if (e.fail && !e.pass && e.value[31:28] >= 1 && e.value[31:28] <= 4) cg_end.sample(e.value[31:28]);
  endfunction

  // ---- Cycle monitor: a mailbox that changed from one cycle to the next --------------------------
  function void write_cv_cyc(lanesim_cycle_obs o);
    if (o.kind == CYC_START) return;
    if (o.kind != CYC_ROWS) begin
      mbox_prev.delete();
      return;
    end
    for (int i = 0; i < N_MBOX; i++) begin
      int unsigned k = MBOX_TILE[i] * 1024 + MBOX_ROW[i];
      logic [63:0] v = o.rows.exists(k) ? o.rows[k] : '0;
      if (mbox_prev.size() == N_MBOX && o.cyc > 0 && v !== mbox_prev[i]) cg_mailbox.sample(0);
    end
    mbox_prev.delete();
    for (int i = 0; i < N_MBOX; i++) begin
      int unsigned k = MBOX_TILE[i] * 1024 + MBOX_ROW[i];
      mbox_prev.push_back(o.rows.exists(k) ? o.rows[k] : '0);
    end
  endfunction

  function real total();
    real s = 0;
    foreach (groups[g]) s += groups[g].coverage();
    return s / groups.size();
  endfunction

  function void report_phase(uvm_phase phase);
    string s = "\n";
    string miss = "";
    foreach (groups[g]) begin
      s = {s, $sformatf("  %-12s %5.1f%%\n", groups[g].name, groups[g].coverage())};
      miss = {miss, groups[g].missing()};
    end
    s = {s, $sformatf("  not hit:%s\n", miss == "" ? " none" : miss)};
    s = {s, $sformatf("  coverage  %0.1f%%", total())};
    `uvm_info("COVERAGE", s, UVM_NONE)
  endfunction
endclass
