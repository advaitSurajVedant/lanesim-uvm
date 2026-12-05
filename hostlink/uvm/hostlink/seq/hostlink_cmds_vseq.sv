// hostlink_cmds_test: every command after every command, back to back; every tile; every load
// kind; then random commands with no gaps
class hostlink_cmds_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_cmds_vseq)
  function new(string name = "hostlink_cmds_vseq");
    super.new(name);
  endfunction
  task body();
    cmd_op_e ops [4] = '{CMD_WRITE, CMD_RUN, CMD_READ, CMD_LOAD};
    foreach (ops[a]) foreach (ops[b]) begin
      send(make(ops[a], $urandom_range(15), $urandom_range(15), rand_word()), 2);
      send(make(ops[b], $urandom_range(15), $urandom_range(15), rand_word()));
    end
    for (int t = 0; t < 16; t++) begin
      int unsigned row = $urandom_range(2047);
      logic [74:0] w = rand_word();
      send(make(CMD_WRITE, t, row, w));
      send(make(CMD_LOAD, t, $urandom_range(1023), rand_word()));       // LOAD_PROG
      send(make(CMD_LOAD, t, 1024, rand_word()));                       // LOAD_FF_BASE
      send(make(CMD_READ, t, row, '0));
    end
    for (int k = 0; k < 4; k++)
      for (int i = 0; i < 4; i++) send(make(CMD_LOAD, $urandom_range(15), (k << 10) | $urandom_range(1023), rand_word()));
    send(make(CMD_RUN, 0, 0, '0));
    p_gap = 0;
    traffic(n_cmds);
    drain();
  endtask
endclass
