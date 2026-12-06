// Perf: counts cluster clocks at the boundary while the perf window (system_cfg.perf_on) is on.
// Running is from the clock with start to the clock with done, as the cluster's own make perf
// counts it. Per simulated cycle is from one start to the next. A RUN of N is from its first
// start to its last done, over N. It only reads what the boundary monitor saw.
class system_perf extends uvm_subscriber #(system_boundary_obs);
  `uvm_component_utils(system_perf)
  system_cfg       cfg;
  longint unsigned t_start = 0, t_first = 0, t_done = 0, t_prev_start = 0;
  longint unsigned run_sum = 0, period_sum = 0;
  int unsigned     n_runs = 0, n_periods = 0, n_starts = 0;
  longint unsigned dones = 0;               // every done, window or not; the watchdog reads it

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(system_cfg)::get(this, "", "scfg", cfg)) `uvm_fatal("NOCFG", "system_cfg not set")
  endfunction

  function void clear();
    run_sum = 0; period_sum = 0; n_runs = 0; n_periods = 0; n_starts = 0;
  endfunction

  function void write(system_boundary_obs o);
    if (o.rst_edge) return;
    if (o.done === 1'b1) dones++;
    if (!cfg.perf_on) return;
    if (o.start === 1'b1) begin
      if (n_starts == 0) t_first = o.clk_n;
      else begin
        period_sum += o.clk_n - t_prev_start;
        n_periods++;
      end
      t_prev_start = o.clk_n;
      t_start      = o.clk_n;
      n_starts++;
    end
    if (o.done === 1'b1 && n_starts > 0) begin
      run_sum += o.clk_n - t_start;
      n_runs++;
      t_done = o.clk_n;
    end
  endfunction

  function real running();
    return n_runs == 0 ? 0.0 : real'(run_sum) / n_runs;
  endfunction
  function real per_cycle();
    return n_periods == 0 ? 0.0 : real'(period_sum) / n_periods;
  endfunction
  // first start to last done, per run
  function real per_run_in_one(int unsigned n);
    return real'(t_done - t_first) / n;
  endfunction
endclass
