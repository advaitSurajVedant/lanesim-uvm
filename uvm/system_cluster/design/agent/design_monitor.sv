// Monitor: passive. Collects the output rows the driver reads after every run.
class design_monitor extends uvm_monitor;
  `uvm_component_utils(design_monitor)
  uvm_analysis_port #(cycle_result) ap;
  virtual cluster_if c;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(virtual cluster_if)::get(this, "", "cluster_vif", c))
      `uvm_fatal("NOCFG", "cluster_vif not set")
  endfunction

  task run_phase(uvm_phase phase);
    int unsigned n = 0;
    int unsigned asked[$];                    // output bits requested, waiting for row_rvalid
    cycle_result res = cycle_result::type_id::create("cluster_result");
    forever begin
      @(posedge c.clk);
      if (c.row_rvalid === 1'b1) begin
        if (asked.size() == 0) `uvm_error("MON", "row_rvalid with no output read outstanding")
        else begin
          int unsigned k = asked.pop_front();
          for (int i = 0; i < LANES; i++) begin
            res.out_vec[i][k] = c.row_rdata[i];
            res.known[i][k]   = 1'b1;
          end
        end
      end
      if (c.out_re === 1'b1) asked.push_back(c.out_idx);
      if (c.cycle_end === 1'b1) begin
        res.cycle = n++;
        ap.write(res);
        res = cycle_result::type_id::create("cluster_result");
      end
    end
  endtask
endclass
