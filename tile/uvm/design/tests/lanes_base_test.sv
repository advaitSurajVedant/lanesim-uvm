// Base test: a design's tests extend this and say which stimulus each lane runs
class lanes_base_test extends uvm_test;
  `uvm_component_utils(lanes_base_test)
  lanes_env    env;
  lane_stim    stims [LANES];
  int unsigned n_cycles = 200;
  int unsigned seed = 1;

  function new(string name, uvm_component parent);
    super.new(name, parent);
  endfunction

  // Override: return the stimulus for one lane.
  virtual function lane_stim make_stim(int lane);
    `uvm_fatal("NOSTIM", "this test does not say what each lane runs")
    return null;
  endfunction

  function void build_phase(uvm_phase phase);
    int unsigned v;
    env = lanes_env::type_id::create("env", this);
    if ($value$plusargs("CYCLES=%d", v)) n_cycles = v;
    if ($value$plusargs("SEED=%d", v)) seed = v;
  endfunction

  task run_phase(uvm_phase phase);
    batch_seq seq = batch_seq::type_id::create("seq");
    phase.raise_objection(this);
    for (int i = 0; i < LANES; i++) begin
      stims[i] = make_stim(i);
      stims[i].seed = seed * 1000003 + i * 7919 + 1;   // every lane different, never 0
      if (stims[i].seed == 0) stims[i].seed = 1;
    end
    env.sb.stims = stims;
    seq.stims    = stims;
    seq.n_cycles = n_cycles;
    `uvm_info("TEST", $sformatf("%s: %0d lanes x %0d cycles, seed %0d, lanes run: %s",
                                get_type_name(), LANES, n_cycles, seed, lane_summary()), UVM_LOW)
    seq.start(env.sqr);
    #100;                      // let the last results reach the scoreboard
    phase.drop_objection(this);
  endtask

  // "random x8, overflow x8, ..." for the log
  function string lane_summary();
    int    count [string];
    string order [$];
    string s = "";
    for (int i = 0; i < LANES; i++) begin
      if (!count.exists(stims[i].kind)) begin
        count[stims[i].kind] = 0;
        order.push_back(stims[i].kind);
      end
      count[stims[i].kind]++;
    end
    foreach (order[k]) s = {s, (k == 0) ? "" : ", ", $sformatf("%s x%0d", order[k], count[order[k]])};
    return s;
  endfunction
endclass
