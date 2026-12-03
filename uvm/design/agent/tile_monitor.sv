// Monitors: passive, they only watch the interfaces
class tile_monitor extends uvm_monitor;
  `uvm_component_utils(tile_monitor)
  uvm_analysis_port #(cycle_result) ap;
  virtual lanesim_if t;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    lanes_cfg cfg;
    if (!uvm_config_db #(lanes_cfg)::get(this, "", "cfg", cfg))
      `uvm_fatal("NOCFG", "lanes_cfg not set")
    t = cfg.tile_vif;
  endfunction

  task run_phase(uvm_phase phase);
    int unsigned n = 0;
    int unsigned asked[$];                    // output bits requested, waiting for row_rvalid
    cycle_result res = cycle_result::type_id::create("tile_result");
    forever begin
      @(posedge t.clk);
      if (t.row_rvalid === 1'b1) begin
        if (asked.size() == 0) `uvm_error("MON", "row_rvalid with no output read outstanding")
        else begin
          int unsigned k = asked.pop_front();
          for (int i = 0; i < LANES; i++) begin
            res.out_vec[i][k] = t.row_rdata[i];
            res.known[i][k]   = 1'b1;
          end
        end
      end
      if (t.out_re === 1'b1) asked.push_back(t.out_idx);
      if (t.cycle_end === 1'b1) begin
        res.cycle = n++;
        ap.write(res);
        res = cycle_result::type_id::create("tile_result");
      end
    end
  endtask
endclass
