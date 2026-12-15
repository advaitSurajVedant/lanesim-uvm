// Coverage (src/uvm/README.md, Machine, Coverage model): subscribers on the monitors, sampling
// covergroups. It judges nothing and steers nothing. The coverage is the mean of the groups built
// for the design: 7 always; cg_mailbox if the design has mailboxes; cg_bug (code 4, a check output
// read as 1) only for a design with a planted bug (accbug2). Prints each group, the groups below
// 100 % (Verilator gives no per-bin query) and `coverage  x%` for tools/regress.py.
`uvm_analysis_imp_decl(_cv_cmd)
`uvm_analysis_imp_decl(_cv_rsp)
`uvm_analysis_imp_decl(_cv_stream)
`uvm_analysis_imp_decl(_cv_end)
`uvm_analysis_imp_decl(_cv_cyc)

class lanesim_coverage extends uvm_component;
  `uvm_component_utils(lanesim_coverage)
  uvm_analysis_imp_cv_cmd    #(hostlink_obs, lanesim_coverage)      cmd_imp;
  uvm_analysis_imp_cv_rsp    #(hostlink_obs, lanesim_coverage)      rsp_imp;
  uvm_analysis_imp_cv_stream #(cpu_obs, lanesim_coverage)           stream_imp;
  uvm_analysis_imp_cv_end    #(lanesim_end, lanesim_coverage)       end_imp;
  uvm_analysis_imp_cv_cyc    #(lanesim_cycle_obs, lanesim_coverage) cyc_imp;
  lanesim_cfg cfg;
  bit         design_bug;                // the build's design has a planted bug: accbug2
  bit         has_mbox;                  // the design has mailboxes (more than one tile)

  // N of every RUN
  covergroup cg_run_n with function sample(int unsigned n);
    option.per_instance = 1;
    cp: coverpoint n { bins n1 = {[0:1]}; bins n2_9 = {[2:9]}; bins n10_99 = {[10:99]}; bins n100_up = {[100:$]}; }
  endgroup

  // host clocks with in_valid low before every word taken (not the first after a reset)
  covergroup cg_gap with function sample(int unsigned gap);
    option.per_instance = 1;
    cp: coverpoint gap { bins gap0 = {0}; bins gap1_5 = {[1:5]}; bins gap6_up = {[6:$]}; }
  endgroup

  // the end at the pins: 0 pass, else the code (code 4 is in cg_bug); 5: code 3 with a tile in
  // error at the end (a tile's error seen at the host)
  covergroup cg_end with function sample(int k);
    option.per_instance = 1;
    cp: coverpoint k { bins pass = {0}; bins code1 = {1}; bins code2 = {2}; bins code3 = {3};
                       bins code3_tile_error = {5}; }
  endgroup

  // the image's sizes word against the machine's, when the firmware must refuse it: the first
  // reason of lanesim_plan::sizes_case (another tile count, another AW, a deeper program, a
  // deeper table, a reserved bit set). An image it takes is not sampled.
  covergroup cg_sizes with function sample(int k);
    option.per_instance = 1;
    cp: coverpoint k { bins tiles = {0}; bins aw = {1}; bins prog_depth = {2}; bins xchg_depth = {3};
                       bins reserved = {4}; }
  endgroup

  // what a fall of rst_n cut
  covergroup cg_reset with function sample(int k);
    option.per_instance = 1;
    cp: coverpoint k { bins stream = {0}; bins load = {1}; bins run_in_flight = {2}; bins reads_in_flight = {3}; }
  endgroup

  // every output bit read as 0 and as 1 in some lane: sample 2 * bit + value. A check output
  // read as 1 is left out here; it is cg_bug's. k is only as wide as the outputs need: the
  // ignore_bins' "with" walks every value of k's type, and with a 32-bit k that took 8 s at the
  // start of every test.
  localparam int OUT_KW = $clog2(2 * N_OUT + 1);
  covergroup cg_outputs with function sample(bit [OUT_KW-1:0] k);
    option.per_instance = 1;
    cp: coverpoint k {
      bins bit_value[] = {[0:2 * N_OUT - 1]};
      ignore_bins check_1 = cp with (item % 2 == 1 && out_bit_is_check(item / 2));
    }
  endgroup

  // input bits 0 and 1 (rst, en of the accumulator) in some lane of a step: v[0] bit 0, v[1] bit 1
  covergroup cg_rst_en with function sample(int v);
    option.per_instance = 1;
    cp: coverpoint v { bins in0_0_in1_0 = {0}; bins in0_1_in1_0 = {1}; bins in0_0_in1_1 = {2}; bins in0_1_in1_1 = {3}; }
  endgroup

  // a mailbox row that differs from its value in the cycle before. Built only if N_MBOX > 0.
  covergroup cg_mailbox with function sample(bit changed);
    option.per_instance = 1;
    cp: coverpoint changed { bins changed = {1}; }
  endgroup

  // what only a design with a bug can show. Built only for such a design (accbug2).
  covergroup cg_bug with function sample(int k);
    option.per_instance = 1;
    cp: coverpoint k { bins code4 = {0}; bins a_check_1 = {1}; }
  endgroup

  // what the monitors showed since the last reset
  int          pending[$];               // per result to come: -1 a RUN, else the READ's output bit
  bit          any_run;                  // a RUN since the reset
  bit          last_load;                // the last command was a LOAD
  int unsigned writes;                   // WRITEs since the reset
  logic [63:0] in01[2];                  // input bits 0 and 1 in this step
  int unsigned gap;                      // clocks with in_valid low since the last word taken
  bit          took;                     // a word taken since the reset
  int unsigned takes;                    // words taken since the reset
  logic [31:0] msizes;                   // the machine's sizes word
  logic [63:0] mbox_prev[$];

  // The covergroups are made here, as the language asks of embedded ones; which are made depends
  // on the design, so the configuration is read here too.
  function new(string name, uvm_component parent);
    super.new(name, parent);
    cmd_imp    = new("cmd_imp", this);
    rsp_imp    = new("rsp_imp", this);
    stream_imp = new("stream_imp", this);
    end_imp    = new("end_imp", this);
    cyc_imp    = new("cyc_imp", this);
    if (!uvm_config_db #(lanesim_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "lanesim_cfg not set")
    design_bug = cfg.dname == "accbug2";
    has_mbox   = N_MBOX > 0;
    cg_run_n   = new();
    cg_gap     = new();
    cg_end     = new();
    cg_sizes   = new();
    msizes     = lanesim_plan::machine_sizes(cfg.tiles);
    cg_reset   = new();
    cg_outputs = new();
    cg_rst_en  = new();
    if (has_mbox)   cg_mailbox = new();
    if (design_bug) cg_bug     = new();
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
        int b = lanesim_plan::in_bit_of(lanesim_image::row_word(o.c.tile, o.c.addr[ROWF_W-1:0]));
        writes++;
        if (cfg.img != null && writes > cfg.img.n_init && b >= 0 && b < 2) in01[b] = o.c.data[63:0];
      end
      CMD_RUN: begin
        any_run = 1'b1;
        pending.push_back(-1);
        cg_run_n.sample(o.c.data[31:0]);
        for (int v = 0; v < 4; v++)
          if (((v[0] ? in01[0] : ~in01[0]) & (v[1] ? in01[1] : ~in01[1])) != 0) cg_rst_en.sample(v);
      end
      CMD_READ: begin
        int unsigned k = {o.c.tile, o.c.addr[ROWF_W-1:0]};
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
    if (o.value != '1) cg_outputs.sample(OUT_KW'(2 * b));
    if (o.value != '0) begin
      if (!out_bit_is_check(b))  cg_outputs.sample(OUT_KW'(2 * b + 1));
      else if (design_bug)       cg_bug.sample(1);
    end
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
      if (took) cg_gap.sample(gap);
      if (takes == 1 && lanesim_plan::sizes_case(o.in_data, msizes) >= 0)
        cg_sizes.sample(lanesim_plan::sizes_case(o.in_data, msizes));
      took = 1'b1;
      takes++;
      gap  = 0;
    end else if (!o.in_valid) gap++;
  endfunction

  // ---- Pin monitor: the end --------------------------------------------------------------------
  function void write_cv_end(lanesim_end e);
    if (!e.done || e.fault) return;
    if (e.pass && !e.fail) cg_end.sample(0);
    else if (e.fail && !e.pass && e.value[31:28] >= 1 && e.value[31:28] <= 3) begin
      cg_end.sample(e.value[31:28]);
      if (e.value[31:28] == 3 && e.tile_error != '0) cg_end.sample(5);
    end
    else if (e.fail && !e.pass && e.value[31:28] == 4 && design_bug) cg_bug.sample(0);
  endfunction

  // ---- Cycle monitor: a mailbox that changed from one cycle to the next --------------------------
  function void write_cv_cyc(lanesim_cycle_obs o);
    if (!has_mbox || o.kind == CYC_START) return;
    if (o.kind != CYC_ROWS) begin
      mbox_prev.delete();
      return;
    end
    for (int i = 0; i < N_MBOX; i++) begin
      int unsigned k = MBOX_TILE[i] * ROWS + MBOX_ROW[i];
      logic [63:0] v = o.rows.exists(k) ? o.rows[k] : '0;
      if (mbox_prev.size() == N_MBOX && o.cyc > 0 && v !== mbox_prev[i]) cg_mailbox.sample(1'b1);
    end
    mbox_prev.delete();
    for (int i = 0; i < N_MBOX; i++) begin
      int unsigned k = MBOX_TILE[i] * ROWS + MBOX_ROW[i];
      mbox_prev.push_back(o.rows.exists(k) ? o.rows[k] : '0);
    end
  endfunction

  // ---- The groups built for this design, by name, and their mean ---------------------------------
  function void groups(ref string name[$], ref real pct[$]);
    name = '{"cg_run_n", "cg_gap", "cg_end", "cg_sizes", "cg_reset", "cg_outputs", "cg_rst_en"};
    pct  = '{cg_run_n.get_coverage(), cg_gap.get_coverage(), cg_end.get_coverage(), cg_sizes.get_coverage(),
             cg_reset.get_coverage(), cg_outputs.get_coverage(), cg_rst_en.get_coverage()};
    if (has_mbox)   begin name.push_back("cg_mailbox"); pct.push_back(cg_mailbox.get_coverage()); end
    if (design_bug) begin name.push_back("cg_bug");     pct.push_back(cg_bug.get_coverage());     end
  endfunction

  function real total();
    string name[$];
    real   pct[$];
    real   s = 0;
    groups(name, pct);
    foreach (pct[g]) s += pct[g];
    return s / pct.size();
  endfunction

  function void report_phase(uvm_phase phase);
    string name[$];
    real   pct[$];
    string s = "\n";
    string miss = "";
    groups(name, pct);
    foreach (name[g]) begin
      s = {s, $sformatf("  %-12s %5.1f%%\n", name[g], pct[g])};
      if (pct[g] < 100.0) miss = {miss, " ", name[g]};
    end
    s = {s, $sformatf("  below 100%%:%s\n", miss == "" ? " none" : miss)};
    s = {s, $sformatf("  coverage  %0.1f%%", total())};
    `uvm_info("COVERAGE", s, UVM_NONE)
  endfunction
endclass
