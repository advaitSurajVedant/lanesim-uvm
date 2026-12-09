// Neighbouring commands against the real cluster, with no gaps between them:
//   - a READ directly behind a WRITE of the same row returns the new value, and a WRITE directly
//     behind a READ of the same row does not change that READ's answer (scratch rows, every tile)
//   - LOAD_FF_BASE takes effect for the next row access: a READ directly behind it translates
//     the row with the new first flip-flop row (scratch rows, every tile; the expected value from
//     the bank rule and the bank, which is the cycle count mod 2)
//   - LOAD_FF_BASE for every tile directly before each RUN, for n_cycles / 4 cycles
//   - a WRITE in the clock before start: every simulated cycle ends its inputs with one
//   - READs of a scratch row directly before each RUN (the barrier), for n_cycles / 4 cycles
//   - a burst of 30 READs, longer than the return buffer, with the host stalled for 600 host
//     clocks
class system_neighbour_vseq extends system_vseq_base;
  `uvm_object_utils(system_neighbour_vseq)
  // The first scratch row: the upper half of a tile's rows starts here (512 at AW = 10).
  localparam int HALF = system_controller::SCRATCH_LO;

  function new(string name = "system_neighbour_vseq");
    super.new(name);
  endfunction

  task body();
    chunk(n_cycles / 4);
    for (int t = 0; t < TILES; t++) begin
      same_row(t);
      ff_base_now(t);
    end
    chunk(3);
    for (int t = 0; t < TILES; t++) ff_base_now(t);      // the other bank (3 runs later)
    p_sequencer.cfg.p_ff_base_before_run = 100;
    chunk(n_cycles / 4);
    p_sequencer.cfg.p_ff_base_before_run = 0;
    p_sequencer.cfg.p_reads_before_run = 100;
    chunk(n_cycles / 4);
    p_sequencer.cfg.p_reads_before_run = 0;
    burst_stalled(30);
    chunk(n_cycles / 4);
  endtask

  // WRITE a, READ, READ, WRITE b, READ, WRITE a, READ on one scratch row: a, a, b, a.
  task same_row(int t);
    logic [ROWF_W-1:0] f = scratch_field($urandom_range(1), HALF + 88 + t);   // 600 + t at AW = 10
    logic [63:0] a = rand_row(), b = rand_row();
    cmd_t c [$];
    c.push_back(make(CMD_WRITE, t, f, DATA_W'(a)));
    c.push_back(make(CMD_READ,  t, f, '0));
    c.push_back(make(CMD_READ,  t, f, '0));
    c.push_back(make(CMD_WRITE, t, f, DATA_W'(b)));
    c.push_back(make(CMD_READ,  t, f, '0));
    c.push_back(make(CMD_WRITE, t, f, DATA_W'(a)));
    c.push_back(make(CMD_READ,  t, f, '0));
    cmds(c);
  endtask

  // The first two rows of the upper half of tile t, HALF and HALF + 1 (512 and 513 at AW = 10):
  // written as plain rows (first flip-flop row ROWS - 2), then read as a flip-flop pair (first
  // flip-flop row HALF, in the upper half) and as plain rows again, each READ directly behind its
  // LOAD_FF_BASE. Then the design's own first flip-flop row comes back.
  task ff_base_now(int t);
    cmd_t c [$];
    c.push_back(make_load(LOAD_FF_BASE, t, 0, DATA_W'(ROWS - 2)));
    c.push_back(make(CMD_WRITE, t, scratch_field(0, HALF), DATA_W'(rand_row())));
    c.push_back(make(CMD_WRITE, t, scratch_field(0, HALF + 1), DATA_W'(rand_row())));
    c.push_back(make_load(LOAD_FF_BASE, t, 0, DATA_W'(HALF)));
    c.push_back(make(CMD_READ, t, scratch_field(0, HALF), '0));
    c.push_back(make(CMD_READ, t, scratch_field(1, HALF), '0));
    c.push_back(make_load(LOAD_FF_BASE, t, 0, DATA_W'(ROWS - 2)));
    c.push_back(make(CMD_READ, t, scratch_field(0, HALF), '0));
    c.push_back(make(CMD_READ, t, scratch_field(0, HALF + 1), '0));
    c.push_back(make_load(LOAD_FF_BASE, t, 0, DATA_W'(FF_BASE[t])));
    cmds(c);
  endtask

  // n READs of one scratch row while the host takes no result for 600 host clocks.
  task burst_stalled(int unsigned n);
    logic [ROWF_W-1:0] f = scratch_field(0, HALF + 188);                       // 700 at AW = 10
    cmd_t c [$];
    int unsigned s_min = p_sequencer.hcfg.stall_min, s_max = p_sequencer.hcfg.stall_max;
    cmds('{make(CMD_WRITE, 0, f, DATA_W'(rand_row()))});
    drain();
    p_sequencer.hcfg.stall_min = 600;
    p_sequencer.hcfg.stall_max = 600;
    p_sequencer.hcfg.p_stall   = 100;
    repeat (2) @(posedge p_sequencer.hcfg.vif.host_clk);
    p_sequencer.hcfg.p_stall   = 0;
    repeat (n) c.push_back(make(CMD_READ, 0, f, '0));
    cmds(c);
    drain();
    p_sequencer.hcfg.stall_min = s_min;
    p_sequencer.hcfg.stall_max = s_max;
  endtask
endclass
