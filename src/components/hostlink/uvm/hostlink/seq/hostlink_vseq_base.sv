// Base virtual sequence: send commands, make random traffic, change the clocks, pulse the reset,
// and wait until everything sent has been checked.
class hostlink_vseq_base extends uvm_sequence;
  `uvm_object_utils(hostlink_vseq_base)
  `uvm_declare_p_sequencer(hostlink_vsqr)

  int unsigned n_cmds  = 400;
  // random command mix, as weights: WRITE, RUN, READ, LOAD
  int unsigned w_write = 30, w_run = 15, w_read = 35, w_load = 20;
  int unsigned p_gap   = 30;      // % of commands with idle host clocks before them
  int unsigned gap_max = 4;

  function new(string name = "hostlink_vseq_base");
    super.new(name);
  endfunction

  task host_clocks(int unsigned n);
    repeat (n) @(posedge p_sequencer.cfg.vif.host_clk);
  endtask

  // virtual: the register front-end level sends a command through the bus instead
  virtual task send(cmd_t c, int unsigned gap = 0);
    hostlink_cmd_seq s = hostlink_cmd_seq::type_id::create("s");
    s.it   = hostlink_cmd_item::type_id::create("it");
    s.it.c   = c;
    s.it.gap = gap;
    s.start(p_sequencer.cmd_sqr);
  endtask

  static function logic [DATA_W-1:0] rand_word();
    return {(DATA_W - 64)'($urandom), $urandom, $urandom};
  endfunction

  function cmd_t make(cmd_op_e op, int unsigned tile, int unsigned addr, logic [DATA_W-1:0] data);
    cmd_t c;
    c.op   = op;
    c.tile = TILE_W'(tile);
    c.addr = ADDR_W'(addr);
    c.data = data;
    return c;
  endfunction

  // A RUN of n simulated cycles.
  function cmd_t make_run(int unsigned n);
    return make(CMD_RUN, 0, 0, DATA_W'(n));
  endfunction

  // A random N for a RUN: 0 (1 in 10), 1 (6 in 10), 2 to 9 (2 in 10), 10 to 20 (1 in 10).
  static function int unsigned rand_n();
    int unsigned k = $urandom_range(9);
    return k == 0 ? 0 : k < 7 ? 1 : k < 9 ? $urandom_range(9, 2) : $urandom_range(20, 10);
  endfunction

  // A random command of kind op. Rows come mostly from a small set, so reads find rows that were
  // written. A RUN gets a random N.
  function cmd_t rand_cmd_of(cmd_op_e op);
    int unsigned addr = ($urandom_range(9) < 8) ? $urandom_range(15) : $urandom_range((1 << ADDR_W) - 1);
    if (op == CMD_RUN) return make_run(rand_n());
    return make(op, $urandom_range((1 << TILE_W) - 1), addr, rand_word());
  endfunction

  // A random command, from the weights.
  function cmd_t rand_cmd();
    int unsigned k = $urandom_range(w_write + w_run + w_read + w_load - 1);
    return rand_cmd_of(k < w_write ? CMD_WRITE : k < w_write + w_run ? CMD_RUN :
                       k < w_write + w_run + w_read ? CMD_READ : CMD_LOAD);
  endfunction

  function int unsigned rand_gap();
    return ($urandom_range(99) < p_gap) ? $urandom_range(gap_max, 1) : 0;
  endfunction

  task traffic(int unsigned n);
    repeat (n) send(rand_cmd(), rand_gap());
  endtask

  // Wait until every command sent has reached the cluster and every result has come back, then
  // a little longer, so an extra word would still be seen.
  virtual task drain();
    do host_clocks(1); while (p_sequencer.sb.outstanding() > 0);
    host_clocks(40);
  endtask

  task set_clocks(real host_ns, real cluster_ns);
    drain();
    p_sequencer.cfg.vif.host_ns    = host_ns;
    p_sequencer.cfg.vif.cluster_ns = cluster_ns;
    host_clocks(4);
    `uvm_info("CLOCKS", $sformatf("host clock %0.2f ns, cluster clock %0.2f ns", host_ns, cluster_ns), UVM_LOW)
  endtask

  // rst_n low for `periods` periods of the slower clock (3 by default), between host clock edges,
  // then both sides out.
  task pulse_reset(real periods = 3.0);
    real slow = p_sequencer.cfg.vif.host_ns > p_sequencer.cfg.vif.cluster_ns ?
                p_sequencer.cfg.vif.host_ns : p_sequencer.cfg.vif.cluster_ns;
    @(posedge p_sequencer.cfg.vif.host_clk);
    #(0.3 * p_sequencer.cfg.vif.host_ns);
    p_sequencer.cfg.vif.rst_n = 1'b0;
    #(periods * slow);
    p_sequencer.cfg.vif.rst_n = 1'b1;
    #(4.0 * slow);
  endtask

  task cluster_clocks(int unsigned n);
    repeat (n) @(posedge p_sequencer.cfg.vif.cluster_clk);
  endtask

  task body();
    traffic(n_cmds);
    drain();
  endtask
endclass
