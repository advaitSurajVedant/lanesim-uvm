// Result driver: plays the host's result port. rsp_ready is high except during stalls: on each
// clock a stall starts with chance p_stall % and lasts stall_min to stall_max clocks (cfg).
class hostlink_rsp_driver extends uvm_component;
  `uvm_component_utils(hostlink_rsp_driver)
  hostlink_cfg        cfg;
  virtual hostlink_if v;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(hostlink_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "hostlink_cfg not set")
    v = cfg.vif;
  endfunction

  task run_phase(uvm_phase phase);
    int unsigned left = 0;
    v.rsp_ready <= 1'b0;
    forever begin
      @(negedge v.host_clk);
      if (left == 0 && cfg.p_stall > 0 && $urandom_range(99) < cfg.p_stall)
        left = $urandom_range(cfg.stall_max, cfg.stall_min);
      if (left > 0) begin
        v.rsp_ready <= 1'b0;
        left--;
      end else begin
        v.rsp_ready <= 1'b1;
      end
    end
  endtask
endclass
