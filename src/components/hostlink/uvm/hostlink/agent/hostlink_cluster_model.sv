// Cluster model: stands in for the cluster on the cluster clock, as src/components/cluster/README.md specifies
// its ports. It is written from that page alone and knows nothing about the hostlink.
//
//   load_we    stores the word, by kind: LOAD_PROG by tile and address, LOAD_FF_BASE by tile,
//              LOAD_XCHG by address, LOAD_XCHG_LEN once
//   row_we     stores the row of tile row_tile at row field row_addr (any 11-bit field)
//   row_re     answers row_rvalid with the row CLUSTER_RD_LAT clocks later, in order, one access
//              per clock, also in the clock before start; a row never written reads 0. The row
//              is the one on the clock of row_re, so a WRITE right after it does not change it
//   start      busy goes high on the next clock for run_min to run_max clocks (cfg), then done
//              pulses once, with busy low, and cycles counts the run. A read still in flight when
//              start comes is answered with its row inverted: the cluster does not promise a row
//              read across a run, and the hostlink must not start one
//   tile >= TILES (cfg.tiles), on a load that names a tile or a row access: ignored, error is
//              set until reset. A read of such a tile is still answered, with 0
//   cfg.err_cycles  error goes high at the done of a run whose cycles count is in the list, as a
//              tile's error would
//
// It reports a check failure when it is touched while busy, or started while busy. Its rows and
// load words stay over a reset (they are memories). cycles starts from cfg.cycles_at_reset (0 by
// default) at each reset. busy, done, error, cycles and pending reads
// are reset by rst_n when cfg.cluster_reset is 1; with 0 the cluster has its own reset and keeps
// all of them over the hostlink's reset.
class hostlink_cluster_model extends uvm_component;
  `uvm_component_utils(hostlink_cluster_model)
  hostlink_cfg        cfg;
  virtual hostlink_if v;

  logic [63:0]  rows  [int];       // key: {tile, row field}
  logic [DATA_W-1:0] loads [int];       // key: {kind, tile, address}, unused fields 0
  bit           error  = 1'b0;
  logic [31:0]  cycles = '0;
  int unsigned  busy_left = 0;
  logic [65:0]  pipe [CLUSTER_RD_LAT];   // pending reads: {spoiled by a start, valid, row}, oldest last
  int unsigned  check_failures = 0;
  // for measurements: cluster clocks since time 0, and the clock of every start
  longint unsigned clocks = 0;
  longint unsigned start_clock[$];
  longint unsigned read_clock[$];

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "hostlink_cfg not set")
    v = cfg.vif;
  endfunction

  static function int load_key(logic [KIND_W-1:0] sel, logic [TILE_W-1:0] tile, logic [LADDR_W-1:0] addr);
    case (sel)
      2'd0:    return {sel, tile, addr};       // LOAD_PROG
      2'd1:    return {sel, tile, LADDR_W'(0)};    // LOAD_FF_BASE
      2'd2:    return {sel, TILE_W'(0), addr};    // LOAD_XCHG
      default: return {sel, TILE_W'(0), LADDR_W'(0)};    // LOAD_XCHG_LEN
    endcase
  endfunction

  static function bit load_names_tile(logic [1:0] sel);
    return sel == 2'd0 || sel == 2'd1;
  endfunction

  task clear();
    error     = 1'b0;
    cycles    = cfg.cycles_at_reset;
    busy_left = 0;
    foreach (pipe[i]) pipe[i] = '0;
    v.busy       <= 1'b0;
    v.done       <= 1'b0;
    v.error      <= 1'b0;
    v.cycles     <= cfg.cycles_at_reset;
    v.row_rvalid <= 1'b0;
    v.row_rdata  <= '0;
  endtask

  function void fail(string msg);
    check_failures++;
    `uvm_error("CLUSTER_MODEL", msg)
  endfunction

  task run_phase(uvm_phase phase);
    clear();
    fork
      forever begin
        @(negedge v.rst_n);
        if (cfg.cluster_reset) clear();
      end
      forever begin
        @(posedge v.cluster_clk);
        if (v.rst_n !== 1'b1 && cfg.cluster_reset) clear();
        else step();
      end
    join
  endtask

  // One rising edge of the cluster clock. busy_left > 0 means busy was high before this edge.
  task step();
    bit          busy_now = busy_left > 0;
    logic [65:0] answer   = '0;
    clocks++;
    if (busy_now && (v.load_we === 1'b1 || v.row_we === 1'b1 || v.row_re === 1'b1))
      fail("the cluster was loaded, written or read while busy");
    if (busy_now && v.start === 1'b1)
      fail("start pulsed while the cluster was busy");

    if (v.load_we === 1'b1 && !busy_now) begin
      if (load_names_tile(v.load_sel) && v.load_tile >= cfg.tiles) error = 1'b1;
      else loads[load_key(v.load_sel, v.load_tile, v.load_addr)] = v.load_wdata;
    end
    if (v.row_we === 1'b1 && !busy_now) begin
      if (v.row_tile >= cfg.tiles) error = 1'b1;
      else rows[{v.row_tile, v.row_addr}] = v.row_wdata;
    end
    if (v.row_re === 1'b1 && !busy_now) begin
      answer[64] = 1'b1;
      read_clock.push_back(clocks);
      if (v.row_tile >= cfg.tiles) error = 1'b1;
      else if (rows.exists({v.row_tile, v.row_addr})) answer[63:0] = rows[{v.row_tile, v.row_addr}];
    end

    // reads: asked at this edge, driven CLUSTER_RD_LAT - 1 edges later, so seen at the
    // CLUSTER_RD_LAT-th edge
    for (int i = CLUSTER_RD_LAT - 1; i > 0; i--) pipe[i] = pipe[i - 1];
    pipe[0] = answer;
    v.row_rvalid <= pipe[CLUSTER_RD_LAT - 1][64];
    v.row_rdata  <= pipe[CLUSTER_RD_LAT - 1][65] ? ~pipe[CLUSTER_RD_LAT - 1][63:0]
                                                 : pipe[CLUSTER_RD_LAT - 1][63:0];

    // runs
    v.done <= 1'b0;
    if (busy_now) begin
      busy_left--;
      if (busy_left == 0) begin
        cycles++;
        if (cycles inside {cfg.err_cycles}) error = 1'b1;
        v.busy   <= 1'b0;
        v.done   <= 1'b1;
        v.cycles <= cycles;
      end
    end else if (v.start === 1'b1) begin
      busy_left = $urandom_range(cfg.run_max, cfg.run_min);
      foreach (pipe[i]) if (pipe[i][64]) pipe[i][65] = 1'b1;
      v.busy <= 1'b1;
      start_clock.push_back(clocks);
    end
    v.error <= error;
  endtask
endclass
