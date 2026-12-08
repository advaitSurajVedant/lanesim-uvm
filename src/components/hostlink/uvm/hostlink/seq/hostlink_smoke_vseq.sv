// hostlink_smoke_test: each command a few times, by hand
class hostlink_smoke_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_smoke_vseq)
  function new(string name = "hostlink_smoke_vseq");
    super.new(name);
  endfunction
  task body();
    for (int k = 0; k < (1 << KIND_W); k++) send(make(CMD_LOAD, 1, (k << LADDR_W) | 7, rand_word()));
    send(make(CMD_WRITE, 0, 5, DATA_W'(64'h0123_4567_89ab_cdef)));
    send(make(CMD_WRITE, 1, (1 << ROW_AW) + 3, DATA_W'(64'hfeed_f00d_dead_beef)));
    send(make(CMD_READ, 0, 5, '0));
    send(make(CMD_READ, 1, (1 << ROW_AW) + 3, '0));
    send(make_run(1));
    send(make(CMD_READ, 2, 9, '0));                // a row never written reads 0
    send(make_run(3), 3);
    send(make_run(0));
    drain();
  endtask
endclass
