// A real tile raises error (S11). For every tile k and each cause: LOAD_PROG puts one bad
// instruction into tile k's program, before its EDGE, in place of one of the design's own; then a
// RUN of 1 (its result: error = 1, cycles one more) and a RUN of 5 (stops after 1 cycle, error = 1).
// The controller's model predicts both results and which tile raises error; the scoreboard
// compares them and the tiles the tile-error monitor saw. Then a reset, the design loaded again
// (the bad word is overwritten), and the lane stimulus goes on, every row compared.
//   cause 0  an unknown opcode (3 to 15) in place of any instruction before EDGE
//   cause 1  a LUT with source k outside memory bank k (addr[2:1] of one source changed)
// one_cause = 1: only one cause per tile (cause k mod 2), for the closure test.
class system_tile_error_vseq extends system_vseq_base;
  `uvm_object_utils(system_tile_error_vseq)
  bit one_cause = 1'b0;

  function new(string name = "system_tile_error_vseq");
    super.new(name);
  endfunction

  // Instruction i of tile t's program with the given cause planted, and i itself (random, before
  // the program's first EDGE; for cause 1 a LUT).
  function logic [IW-1:0] bad_word(int unsigned t, int unsigned cause, output int unsigned i);
    logic [IW-1:0] prog [$] = p_sequencer.ctrl.prog[t];
    int unsigned   cand [$];
    instr_t        w;
    foreach (prog[a]) begin
      if (instr_t'(prog[a]).op == OP_EDGE) break;
      if (cause == 0 || instr_t'(prog[a]).op == OP_LUT) cand.push_back(a);
    end
    if (cand.size() == 0) `uvm_fatal("TILE_ERROR", $sformatf("tile %0d has no instruction for cause %0d", t, cause))
    i = cand[$urandom_range(cand.size() - 1)];
    w = instr_t'(prog[i]);
    if (cause == 0) w.op = op_e'(4'($urandom_range(15, 3)));
    else case ($urandom_range(3))
      0: w.src0.addr[2:1] = 2'(0 + $urandom_range(3, 1));
      1: w.src1.addr[2:1] = 2'(1 + $urandom_range(3, 1));
      2: w.src2.addr[2:1] = 2'(2 + $urandom_range(3, 1));
      default: w.src3.addr[2:1] = 2'(3 + $urandom_range(3, 1));
    endcase
    return IW'(w);
  endfunction

  task body();
    int unsigned rounds  = one_cause ? TILES : 2 * TILES;
    int unsigned between = n_cycles / (rounds + 1);
    chunk(between);
    for (int unsigned t = 0; t < TILES; t++)
      for (int unsigned cause = 0; cause < 2; cause++) begin
        cmd_t          c [$];
        int unsigned   i;
        logic [IW-1:0] w;
        string         why;
        if (one_cause && cause != t % 2) continue;
        w = bad_word(t, cause, i);
        why = cause == 0 ? "unknown opcode" : "LUT source outside its memory bank";
        `uvm_info("TILE_ERROR", $sformatf("tile %0d, %s: instruction %0d becomes %h", t, why, i, w), UVM_LOW)
        c.push_back(make_load(LOAD_PROG, t, i, DATA_W'(w)));
        c.push_back(make(CMD_RUN, 0, 0, DATA_W'(1)));
        c.push_back(make(CMD_RUN, 0, 0, DATA_W'(5)));
        cmds(c);
        reset_and_reload(RST_IDLE);
        chunk(between);
      end
  endtask
endclass
