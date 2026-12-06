// Reference monitor: passive, on every copy. At sample it takes the inputs, the outputs and every
// flip-flop (ff_vec) before the edge; at post the flip-flops after it; then reports the cycle.
class lanesim_ref_monitor extends uvm_monitor;
  `uvm_component_utils(lanesim_ref_monitor)
  uvm_analysis_port #(lanesim_ref_item) ap;
  lanesim_cfg cfg;

  function new(string name, uvm_component parent);
    super.new(name, parent);
    ap = new("ap", this);
  endfunction

  function void build_phase(uvm_phase phase);
    if (!uvm_config_db #(lanesim_cfg)::get(this, "", "cfg", cfg)) `uvm_fatal("NOCFG", "lanesim_cfg not set")
  endfunction

  task run_phase(uvm_phase phase);
    foreach (cfg.ref_vif[k]) begin
      fork
        automatic int unsigned c = k;
        watch(c);
      join_none
    end
    wait fork;
  endtask

  task watch(int unsigned copy);
    virtual lanesim_ref_if v = cfg.ref_vif[copy];
    forever begin
      lanesim_ref_item it;
      @(posedge v.sample);
      it      = lanesim_ref_item::type_id::create("ref");
      it.copy = copy;
      it.cyc  = v.cyc;
      it.step = v.step;
      for (int l = 0; l < LANES; l++) begin
        for (int b = 0; b < N_IN; b++)  it.in_bits[b][l]  = v.in_vec[l][b];
        for (int b = 0; b < N_OUT; b++) it.out_bits[b][l] = v.out_vec[l][b];
        for (int f = 0; f < NFF; f++)   it.ff_pre[f][l]   = v.ff_vec[l][f];
      end
      @(posedge v.post);
      for (int l = 0; l < LANES; l++)
        for (int f = 0; f < NFF; f++) it.ff_post[f][l] = v.ff_vec[l][f];
      ap.write(it);
    end
  endtask
endclass
