// Base sequence on the controller's sequencer. A test's sequence extends it. It runs the lane
// stimulus the test made in chunks (batch_seq, the tile's), and sends the controller its other
// kinds of work: load, reset, directed commands, drain. Clock periods change only after a drain.
class system_vseq_base extends uvm_sequence #(cycle_item);
  `uvm_object_utils(system_vseq_base)
  `uvm_declare_p_sequencer(system_sequencer)

  int unsigned n_cycles = 100;            // the test's CYCLES

  function new(string name = "system_vseq_base");
    super.new(name);
  endfunction

  // Default: n_cycles of the test's lane stimulus.
  task body();
    chunk(n_cycles);
  endtask

  // n simulated cycles of the test's lane stimulus.
  task chunk(int unsigned n);
    batch_seq b = batch_seq::type_id::create("batch");
    b.stims    = p_sequencer.stims;
    b.n_cycles = n;
    b.start(p_sequencer, this);
  endtask

  task send_item(system_cycle_item it);
    start_item(it);
    finish_item(it);
  endtask

  function system_cycle_item item(sys_kind_e kind);
    system_cycle_item it = system_cycle_item::type_id::create("it");
    it.kind = kind;
    return it;
  endfunction

  task load();
    send_item(item(SYS_LOAD));
  endtask

  task drain();
    send_item(item(SYS_DRAIN));
  endtask

  task cmds(cmd_t c [$]);
    system_cycle_item it = item(SYS_CMDS);
    it.cmds = c;
    send_item(it);
  endtask

  // One simulated cycle, outside the lane stimulus: every lane gets in_vec; RUN of n.
  task cycle(in_vec_t in_vec, int unsigned n = 1, bit compare = 1'b1);
    system_cycle_item it = item(SYS_CYCLE);
    foreach (it.in_vec[i]) it.in_vec[i] = in_vec;
    it.n_run   = n;
    it.compare = compare;
    send_item(it);
  endtask

  // rst_n pulsed in the given way, the design loaded again, then two cycles with rst = 1 in every
  // lane, not compared, so the design and the reference hold the same state again (the
  // accumulator's state is in sum, valid, was_rst, was_en, old_sum and old_in: after two such
  // cycles all of it is equal).
  task reset_and_reload(sys_reset_e mode, real len_ns = 0.0);
    system_cycle_item it = item(SYS_RESET);
    in_vec_t v = '0;
    it.reset_mode = mode;
    it.reset_ns   = len_ns;
    send_item(it);
    load();
    v[IN_rst_LSB] = 1'b1;
    repeat (2) cycle(v, 1, 1'b0);
  endtask

  // Change the clock periods once everything sent is back (f_host : f_cluster = 1 / host_ns :
  // 1 / cluster_ns).
  task set_clocks(real host_ns, real cluster_ns);
    drain();
    p_sequencer.hcfg.vif.host_ns    = host_ns;
    p_sequencer.hcfg.vif.cluster_ns = cluster_ns;
    repeat (4) @(posedge p_sequencer.hcfg.vif.host_clk);
    `uvm_info("CLOCKS", $sformatf("host clock %0.1f ns, cluster clock %0.1f ns", host_ns, cluster_ns), UVM_LOW)
  endtask

  // A row field at or above the controller's scratch rows.
  static function logic [ROWF_W-1:0] scratch_field(bit nb, int unsigned addr);
    return {nb, ROW_AW'(addr)};
  endfunction

  static function cmd_t make(cmd_op_e op, int unsigned tile, int unsigned addr, logic [DATA_W-1:0] data);
    return system_controller::make(op, tile, addr, data);
  endfunction

  static function cmd_t make_load(load_sel_e sel, int unsigned tile, int unsigned addr, logic [DATA_W-1:0] word);
    return system_controller::make_load(sel, tile, addr, word);
  endfunction

  static function logic [63:0] rand_row();
    return {$urandom, $urandom};
  endfunction
endclass
