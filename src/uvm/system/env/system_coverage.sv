// Coverage, sampled from what the monitors saw (src/uvm/README.md, Coverage model): the hostlink's
// command, result and cluster monitors (hostlink_obs), the boundary monitor (system_boundary_obs)
// and the controller's link-level checks (system_link_item).
class system_coverage extends uvm_component;
  `uvm_component_utils(system_coverage)
  uvm_analysis_imp_sys_hl   #(hostlink_obs, system_coverage)        hl_imp;
  uvm_analysis_imp_sys_bnd  #(system_boundary_obs, system_coverage) bnd_imp;
  uvm_analysis_imp_sys_link #(system_link_item, system_coverage)    link_imp;
  hostlink_cfg hcfg;

  // Bits of cycles a simulation of this length can toggle both ways: cycles[CYCLES_BITS-1:0].
  // sys_closure_test runs one RUN of 2 ** (CYCLES_BITS - 1) and then resets. The rest would need
  // more runs than a simulation can afford (src/uvm/README.md).
  localparam int CYCLES_BITS = 14;
  localparam int N_BITS      = system_boundary_obs::N_BITS;
  localparam int N_COUNTED   = N_BITS - (32 - CYCLES_BITS);   // cycles is the top field

  typedef enum int {P_FF_BASE_START, P_WRITE_START, P_RUN_WAITED, P_READ_BEHIND_WRITE,
                    P_WRITE_BEHIND_READ, P_READS_6, P_RB_FULL, P_FF_BASE_ACCESS} pair_e;

  covergroup cg_ratio with function sample(int k);
    option.per_instance = 1;
    cp: coverpoint k { bins r1_1 = {0}; bins r1_3 = {1}; bins r3_1 = {2}; bins unrelated = {3}; }
  endgroup

  covergroup cg_run_n with function sample(int unsigned n);
    option.per_instance = 1;
    cp: coverpoint n { bins n1 = {1}; bins n2_9 = {[2:9]}; bins n10_20 = {[10:20]}; bins n21_up = {[21:$]}; }
  endgroup

  covergroup cg_pair with function sample(int p);
    option.per_instance = 1;
    cp: coverpoint p { bins b[] = {[0:7]}; }
  endgroup

  covergroup cg_reset with function sample(int k);
    option.per_instance = 1;
    cp: coverpoint k { bins idle = {0}; bins busy = {1}; bins reads_in_flight = {2}; }
  endgroup

  covergroup cg_error with function sample(int k);
    option.per_instance = 1;
    cp: coverpoint k { bins read_missing_tile = {0}; bins run_with_error = {1}; bins run_stopped_after_1 = {2};
                       bins tile_error_at_host = {3}; }
  endgroup

  covergroup cg_host with function sample(int k);
    option.per_instance = 1;
    cp: coverpoint k { bins result_stall_32_up = {0}; bins command_fifo_full = {1}; }
  endgroup

  // toggle coverage of the boundary
  logic [N_BITS-1:0] prev, rose, fell;
  bit                have_prev = 1'b0;
  system_boundary_obs last;
  int unsigned       cmds = 0;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    hl_imp   = new("hl_imp", this);
    bnd_imp  = new("bnd_imp", this);
    link_imp = new("link_imp", this);
    cg_ratio = new();
    cg_run_n = new();
    cg_pair  = new();
    cg_reset = new();
    cg_error = new();
    cg_host  = new();
    rose     = '0;
    fell     = '0;
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", hcfg)) `uvm_fatal("NOCFG", "hostlink_cfg not set")
  endfunction

  function int ratio_now();
    real h = hcfg.vif.host_ns, c = hcfg.vif.cluster_ns;
    if (h == c) return 0;
    if (h > 2.999 * c && h < 3.001 * c) return 1;     // f_host : f_cluster = 1:3
    if (c > 2.999 * h && c < 3.001 * h) return 2;     // 3:1
    return 3;
  endfunction

  function void write_sys_hl(hostlink_obs o);
    case (o.kind)
      OBS_CMD: begin
        cmds++;
        cg_ratio.sample(ratio_now());
        if (o.c.op == CMD_RUN) cg_run_n.sample(o.c.data[31:0]);
      end
      OBS_RSP_STALL: if (o.len >= 32) cg_host.sample(0);
      OBS_CMD_STALL: cg_host.sample(1);
      OBS_WAIT:      if (o.sel == 0) cg_pair.sample(P_RUN_WAITED);
      OBS_READ:      if (o.len >= 6) cg_pair.sample(P_READS_6);
      OBS_RB:        if (o.len == RB_DEPTH) cg_pair.sample(P_RB_FULL);
      default: ;
    endcase
  endfunction

  function void write_sys_bnd(system_boundary_obs o);
    logic [N_BITS-1:0] b;
    if (o.rst_edge) begin
      cg_reset.sample(o.busy === 1'b1 ? 1 : o.reads > 0 ? 2 : 0);
      return;
    end
    b = o.bits();
    if (have_prev) begin
      rose |= ~prev & b;
      fell |= prev & ~b;
    end
    prev      = b;
    have_prev = 1'b1;
    if (last != null && o.rst_n === 1'b1) begin
      if (o.start === 1'b1 && last.load_we === 1'b1 && last.load_sel == 2'(LOAD_FF_BASE)) cg_pair.sample(P_FF_BASE_START);
      if (o.start === 1'b1 && last.row_we === 1'b1) cg_pair.sample(P_WRITE_START);
      if ((o.row_re === 1'b1 || o.row_we === 1'b1) && last.load_we === 1'b1 && last.load_sel == 2'(LOAD_FF_BASE))
        cg_pair.sample(P_FF_BASE_ACCESS);
      if (o.row_re === 1'b1 && last.row_we === 1'b1 && o.row_tile == last.row_tile && o.row_addr == last.row_addr)
        cg_pair.sample(P_READ_BEHIND_WRITE);
      if (o.row_we === 1'b1 && last.row_re === 1'b1 && o.row_tile == last.row_tile && o.row_addr == last.row_addr)
        cg_pair.sample(P_WRITE_BEHIND_READ);
      if (o.row_re === 1'b1 && int'(o.row_tile) >= TILES) cg_error.sample(0);
    end
    last = o;
  endfunction

  function void write_sys_link(system_link_item t);
    if (t.kind != LINK_CHECK || !t.is_run || t.got !== t.want || t.want[32] !== 1'b1) return;
    cg_error.sample(1);
    if (t.n > 1 && t.ran == 1) cg_error.sample(2);
    if (t.from_tile) cg_error.sample(3);
  endfunction

  // Toggle coverage: both directions of every counted bit, in %.
  function real toggle_cov();
    int unsigned hit = 0;
    for (int k = 0; k < N_COUNTED; k++) hit += rose[k] + fell[k];
    return 100.0 * hit / (2 * N_COUNTED);
  endfunction

  function string untoggled();
    string s = "";
    int unsigned n = 0;
    for (int k = 0; k < N_COUNTED; k++)
      if (!(rose[k] && fell[k]) && n++ < 12)
        s = {s, " ", system_boundary_obs::bit_name(k), rose[k] ? "(fell never)" : fell[k] ? "(rose never)" : "(never)"};
    return n == 0 ? " none" : n > 12 ? $sformatf("%s and %0d more", s, n - 12) : s;
  endfunction

  function real total();
    return (cg_ratio.get_coverage() + cg_run_n.get_coverage() + cg_pair.get_coverage() +
            cg_reset.get_coverage() + cg_error.get_coverage() + cg_host.get_coverage() +
            toggle_cov()) / 7.0;
  endfunction

  function void report_phase(uvm_phase phase);
    `uvm_info("COVERAGE", $sformatf({"\n",
      "  clock ratio (1:1, 1:3, 3:1, unrelated)                              %5.1f%%\n",
      "  RUN count (1, 2-9, 10-20, 21+)                                      %5.1f%%\n",
      "  neighbouring commands at the boundary (8 pairs)                     %5.1f%%\n",
      "  reset (idle, busy, READs in flight)                                 %5.1f%%\n",
      "  error path (READ of a missing tile, RUN with error, stop after 1,   %5.1f%%\n",
      "    a tile's error in a RUN result)\n",
      "  host (result stall of 32+ clocks, command FIFO full)                %5.1f%%\n",
      "  toggles of the boundary, both ways, %0d of %0d bits counted          %5.1f%%\n",
      "  not toggled both ways:%s\n",
      "  coverage          %0.1f%%   over %0d commands"},
      cg_ratio.get_coverage(), cg_run_n.get_coverage(), cg_pair.get_coverage(),
      cg_reset.get_coverage(), cg_error.get_coverage(), cg_host.get_coverage(),
      N_COUNTED, N_BITS, toggle_cov(), untoggled(), total(), cmds), UVM_NONE)
  endfunction
endclass
