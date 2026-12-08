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
      send(rand_cmd_of(ops[a]), 2);
      send(rand_cmd_of(ops[b]));
    end
    for (int t = 0; t < (1 << TILE_W); t++) begin
      int unsigned row = $urandom_range((1 << ROWF_W) - 1);
      logic [DATA_W-1:0] w = rand_word();
      send(make(CMD_WRITE, t, row, w));
      send(make(CMD_LOAD, t, $urandom_range((1 << LADDR_W) - 1), rand_word()));   // LOAD_PROG
      send(make(CMD_LOAD, t, 1 << LADDR_W, rand_word()));                         // LOAD_FF_BASE
      send(make(CMD_READ, t, row, '0));
    end
    for (int k = 0; k < (1 << KIND_W); k++)
      for (int i = 0; i < 4; i++)
        send(make(CMD_LOAD, $urandom_range((1 << TILE_W) - 1), (k << LADDR_W) | $urandom_range((1 << LADDR_W) - 1),
                  rand_word()));
    send(make_run(1));
    p_gap = 0;
    traffic(n_cmds);
    drain();
  endtask
endclass
