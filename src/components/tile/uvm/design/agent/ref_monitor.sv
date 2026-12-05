class ref_monitor extends uvm_monitor;
  `uvm_component_utils(ref_monitor)
  uvm_analysis_port #(cycle_result) ap;
  virtual ref_lanes_if r;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    lanes_cfg cfg;
    if (!uvm_config_db #(lanes_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "lanes_cfg not set")
    r = cfg.ref_vif;
  endfunction

  task run_phase(uvm_phase phase);
    int unsigned n = 0;
    forever begin
      @(posedge r.clk);
      if (r.sample === 1'b1) begin
        cycle_result res = cycle_result::type_id::create("ref_result");
        res.cycle = n++;
        for (int i = 0; i < LANES; i++) begin
          logic [N_OUT-1:0] v;
          v = r.out_vec[i];
          res.in_vec[i] = r.in_vec[i];
          for (int k = 0; k < N_OUT; k++) begin
            res.known[i][k]   = !$isunknown(v[k]);
            res.out_vec[i][k] = (v[k] === 1'b1);
          end
        end
        ap.write(res);
      end
    end
  endtask
endclass
