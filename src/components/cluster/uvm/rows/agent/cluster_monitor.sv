// Monitor: passive. Reports every load word, row write, row read (with whether it was answered
// exactly HOST_RD_LAT clocks later), run and reset. Loads and resets carry the clock edge they were
// seen at, counted from time 0 as cluster_tile_monitor counts.
class cluster_monitor extends uvm_monitor;
  `uvm_component_utils(cluster_monitor)
  uvm_analysis_port #(cluster_obs) ap;
  cluster_agent_cfg  cfg;
  virtual cluster_if c;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(cluster_agent_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "cluster_agent_cfg not set")
    c = cfg.vif;
  endfunction

  function cluster_obs make(obs_kind_e kind);
    cluster_obs o = cluster_obs::type_id::create("obs");
    o.kind = kind;
    return o;
  endfunction

  // The fields of a copy entry's load word (src/components/cluster/README.md, Loading), at the
  // full width of their positions.
  function xchg_load_t unpack_entry(logic [LW-1:0] w);
    xchg_load_t e;
    e.src_row  = w[XL_ROW +: XL_ROW_W];
    e.src_tile = w[XL_TILE +: XL_TILE_W];
    e.dst_row  = w[XL_HALF + XL_ROW +: XL_ROW_W];
    e.dst_tile = w[XL_HALF + XL_TILE +: XL_TILE_W];
    return e;
  endfunction

  task run_phase(uvm_phase phase);
    // The reads of the last HOST_RD_LAT clocks, oldest last: a read seen HOST_RD_LAT clocks ago
    // is answered now.
    localparam int L = HOST_RD_LAT;
    bit          rd_v [L] = '{default: 1'b0};
    tile_t       rd_t [L];
    row_t        rd_f [L];
    bit          running  = 1'b0;
    bit          in_reset = 1'b1;
    int unsigned clocks   = 0;
    longint unsigned edge_n = 0;
    forever begin
      @(posedge c.clk);
      edge_n++;
      if (c.rst_n !== 1'b1) begin
        if (!in_reset) begin
          cluster_obs o = make(O_RESET);
          o.at = edge_n;
          ap.write(o);
        end
        in_reset = 1'b1;
        running  = 1'b0;
        rd_v     = '{default: 1'b0};
        continue;
      end
      in_reset = 1'b0;
      if (rd_v[L - 1]) begin
        cluster_obs o = make(O_ROW_READ);
        o.tile     = rd_t[L - 1];
        o.field    = rd_f[L - 1];
        o.answered = (c.row_rvalid === 1'b1);
        o.value    = c.row_rdata;
        ap.write(o);
      end else if (c.row_rvalid === 1'b1) begin
        `uvm_error("MON", $sformatf("row_rvalid with no read %0d clocks earlier", L))
      end
      for (int i = L - 1; i > 0; i--) begin
        rd_v[i] = rd_v[i - 1]; rd_t[i] = rd_t[i - 1]; rd_f[i] = rd_f[i - 1];
      end
      rd_v[0] = (c.row_re === 1'b1 && c.busy !== 1'b1);
      rd_t[0] = c.row_tile;
      rd_f[0] = c.row_addr;
      if (c.load_we === 1'b1 && c.busy !== 1'b1) begin
        cluster_obs o = make(O_LOAD);
        o.at   = edge_n;
        o.sel  = c.load_sel;
        o.tile = c.load_tile;
        o.addr = c.load_addr;
        o.word = c.load_wdata;
        o.entry = unpack_entry(c.load_wdata);
        ap.write(o);
      end
      if (c.row_we === 1'b1 && c.busy !== 1'b1) begin
        cluster_obs o = make(O_ROW_WRITE);
        o.tile  = c.row_tile;
        o.field = c.row_addr;
        o.value = c.row_wdata;
        ap.write(o);
      end
      if (running && c.busy === 1'b1) clocks++;
      if (c.start === 1'b1 && c.busy !== 1'b1) begin
        running = 1'b1;
        clocks  = 0;
      end else if (running && c.done === 1'b1) begin
        cluster_obs o = make(O_RUN);
        o.clocks = clocks;
        o.error  = c.error;
        o.cycles = c.cycles;
        ap.write(o);
        running = 1'b0;
      end
    end
  endtask
endclass
