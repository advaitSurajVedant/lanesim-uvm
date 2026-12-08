// Cycle monitor: passive, on the cluster clock. Reports each reset and each start; at the first start of the
// cluster after a reset, the load (every tile's program memory and cfg_ff_base, the exchange
// table and its length) and the rows below; after every done of the cluster (every tile done,
// the exchange finished), the rows below. Rows: both rows of every flip-flop pair, every mailbox,
// both rows of every output field's pair, of the build's design (cluster_map_pkg).
//
// It reads cfg.settle cluster clocks after the start or done: a row the host or the exchange
// wrote in the clock before is in the memory by then (2 port stages and the write), and no tile
// writes a row until 9 clocks after its first instruction issues (src/components/tile/README.md).
class lanesim_cycle_monitor extends uvm_monitor;
  `uvm_component_utils(lanesim_cycle_monitor)
  uvm_analysis_port #(lanesim_cycle_obs) ap;
  lanesim_cfg              cfg;
  virtual lanesim_probe_if p;
  int unsigned             want[$];      // the rows, key tile * ROWS + row

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(lanesim_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "lanesim_cfg not set")
    p = cfg.pvif;
    for (int k = 0; k < N_FF; k++) begin
      want.push_back(FF_TILE[k] * ROWS + FF_ROW[k]);
      want.push_back(FF_TILE[k] * ROWS + (FF_ROW[k] ^ 1));
    end
    for (int i = 0; i < N_MBOX; i++) want.push_back(MBOX_TILE[i] * ROWS + MBOX_ROW[i]);
    for (int b = 0; b < N_OUT; b++) begin
      want.push_back(OUT_TILE[b] * ROWS + OUT_FIELD[b][AW-1:0]);
      want.push_back(OUT_TILE[b] * ROWS + (OUT_FIELD[b][AW-1:0] ^ 1));
    end
  endfunction

  task run_phase(uvm_phase phase);
    fork
      watch_reset();
      watch_cluster();
    join
  endtask

  task watch_reset();
    forever begin
      lanesim_cycle_obs o;
      @(negedge p.rst_n);
      o      = lanesim_cycle_obs::type_id::create("obs");
      o.kind = CYC_RESET;
      o.t    = $realtime;
      ap.write(o);
    end
  endtask

  task watch_cluster();
    int unsigned cyc    = 0;
    bit          loaded = 1'b0;
    forever begin
      @(negedge p.cluster_clk);
      if (p.rst_n !== 1'b1) begin
        cyc    = 0;
        loaded = 1'b0;
        continue;
      end
      if (p.start === 1'b1) begin
        lanesim_cycle_obs s = lanesim_cycle_obs::type_id::create("obs");
        s.kind    = CYC_START;
        s.t       = $realtime;
        s.t_event = $realtime;
        s.cyc     = cyc;
        ap.write(s);
        if (!loaded) begin
          loaded = 1'b1;
          read_later(0, 1'b1);
        end
      end
      if (p.done === 1'b1) begin
        cyc++;
        read_later(cyc, 1'b0);
      end
    end
  endtask

  // The rows (and at the first start the load) cfg.settle clocks from now, without holding up
  // the watch: a start can come within those clocks of a done.
  function void read_later(int unsigned cyc, bit with_load);
    realtime te = $realtime;
    fork
      begin
        settle();
        if (p.rst_n === 1'b1) begin
          lanesim_cycle_obs r = rows_obs(cyc);
          r.t_event = te;
          if (with_load) ap.write(load_obs());
          ap.write(r);
        end
      end
    join_none
  endfunction

  task settle();
    repeat (cfg.settle) @(negedge p.cluster_clk);
  endtask

  function lanesim_cycle_obs load_obs();
    lanesim_cycle_obs o = lanesim_cycle_obs::type_id::create("obs");
    o.kind = CYC_LOAD;
    o.t    = $realtime;
    foreach (cfg.tile_probe[t]) begin
      logic [IW-1:0] w[$];
      for (int i = 0; i < PROG_WORDS; i++) w.push_back(cfg.tile_probe[t].prog(i));
      o.prog.push_back(w);
      o.ff_base.push_back(cfg.tile_probe[t].ff_base());
    end
    for (int i = 0; i < XCHG_WORDS; i++) o.xchg.push_back(cfg.cluster_probe.xchg(i));
    o.xchg_len = cfg.cluster_probe.xchg_len();
    return o;
  endfunction

  function lanesim_cycle_obs rows_obs(int unsigned cyc);
    lanesim_cycle_obs o = lanesim_cycle_obs::type_id::create("obs");
    o.kind = CYC_ROWS;
    o.t    = $realtime;
    o.cyc  = cyc;
    foreach (want[i])
      if (want[i] / ROWS < cfg.tile_probe.size())
        o.rows[want[i]] = cfg.tile_probe[want[i] / ROWS].row(want[i] % ROWS);
    return o;
  endfunction
endclass
