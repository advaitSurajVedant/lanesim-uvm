// hostlink_smoke_test: each command a few times, by hand
class hostlink_smoke_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_smoke_vseq)
  function new(string name = "hostlink_smoke_vseq");
    super.new(name);
  endfunction
  task body();
    for (int k = 0; k < 4; k++) send(make(CMD_LOAD, 1, (k << 10) | 7, rand_word()));
    send(make(CMD_WRITE, 0, 5, 75'h0123_4567_89ab_cdef));
    send(make(CMD_WRITE, 1, 1024 + 3, 75'hfeed_f00d_dead_beef));
    send(make(CMD_READ, 0, 5, '0));
    send(make(CMD_READ, 1, 1024 + 3, '0));
    send(make(CMD_RUN, 0, 0, '0));
    send(make(CMD_READ, 2, 9, '0));                // a row never written reads 0
    send(make(CMD_RUN, 0, 0, '0), 3);
    drain();
  endtask
endclass
