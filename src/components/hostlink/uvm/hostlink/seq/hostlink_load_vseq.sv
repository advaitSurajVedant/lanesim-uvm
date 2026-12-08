// hostlink_load_test: LOAD waits until the row port is quiet
//   1. LOAD right behind 1 to 6 READs: it waits for their answers
//   2. LOAD right behind a WRITE, and behind WRITEs 1 to 6 clocks apart: it waits ROW_LAT clocks
//      after the last WRITE
//   3. WRITE, READ right behind a LOAD: they do not wait
class hostlink_load_vseq extends hostlink_vseq_base;
  `uvm_object_utils(hostlink_load_vseq)
  function new(string name = "hostlink_load_vseq");
    super.new(name);
  endfunction
  task body();
    for (int k = 1; k <= 6; k++) begin
      repeat (k) send(rand_cmd_of(CMD_READ));
      send(rand_cmd_of(CMD_LOAD));
      send(rand_cmd_of(CMD_LOAD));
    end
    drain();
    for (int k = 1; k <= 6; k++) begin
      send(rand_cmd_of(CMD_WRITE));
      send(rand_cmd_of(CMD_LOAD));
      repeat (k) send(rand_cmd_of(CMD_WRITE));
      send(make(CMD_LOAD, $urandom_range((1 << TILE_W) - 1), 1 << LADDR_W, rand_word()));   // LOAD_FF_BASE
      send(rand_cmd_of(CMD_WRITE));
      send(rand_cmd_of(CMD_READ));
    end
    drain();
    for (int i = 0; i < 40; i++) begin
      send(rand_cmd_of($urandom_range(1) ? CMD_WRITE : CMD_READ));
      send(rand_cmd_of(CMD_LOAD));
    end
    send(make_run(1));
    drain();
  endtask
endclass
