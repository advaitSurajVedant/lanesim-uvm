// hostlink_regs_smoke_test: each command by hand through the registers, each result read back,
// the registers and SIZES read back, STATUS read.
class hostlink_regs_smoke_vseq extends hostlink_regs_vseq_base;
  `uvm_object_utils(hostlink_regs_smoke_vseq)
  function new(string name = "hostlink_regs_smoke_vseq");
    super.new(name);
  endfunction
  task body();
    logic [31:0] r;
    logic [63:0] res;
    logic [1:0]  s;
    int unsigned w;
    unread_max = 24;
    for (int k = 0; k < (1 << KIND_W); k++) send(make(CMD_LOAD, 1, (k << LADDR_W) | 7, rand_word()));
    send(make(CMD_WRITE, 0, 5, DATA_W'(64'h0123_4567_89ab_cdef)));
    send(make(CMD_WRITE, 1, (1 << ROW_AW) + 3, DATA_W'(64'hfeed_f00d_dead_beef)));
    for (int k = 0; k <= int'(R_CMD3); k++)    // CMD0 to CMD3 read back
      access(reg_addr(regs_e'(k)), 4'b0000, '0, r, w);
    access(reg_addr(R_SIZES), 4'b0000, '0, r, w);
    send(make(CMD_READ, 0, 5, '0));
    send(make(CMD_READ, 1, (1 << ROW_AW) + 3, '0));
    send(make_run(1));
    send(make(CMD_READ, 2, 9, '0));            // a row never written reads 0
    send(make_run(3), 3);
    send(make_run(0));
    status(s);
    host_clocks(200);
    status(s);
    while (owed() > 0) read_result(res);
    status(s);
    drain();
  endtask
endclass
