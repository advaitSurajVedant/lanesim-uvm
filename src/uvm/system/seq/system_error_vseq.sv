// The error path: a READ of tile TILES and of tile 15 returns 0, the next RUN's result has
// error = 1, a RUN of 5 after it stops after 1 cycle. Then a reset, the design loaded again, and
// the lane stimulus goes on.
class system_error_vseq extends system_vseq_base;
  `uvm_object_utils(system_error_vseq)
  int unsigned n_each = 3;

  function new(string name = "system_error_vseq");
    super.new(name);
  endfunction

  task body();
    int unsigned between = n_cycles / (n_each + 1);
    chunk(between);
    repeat (n_each) begin
      cmd_t c [$];
      c.push_back(make(CMD_READ, TILES, $urandom_range((1 << ROWF_W) - 1), '0));
      c.push_back(make(CMD_READ, (1 << TILE_W) - 1, $urandom_range((1 << ROWF_W) - 1), '0));
      c.push_back(make(CMD_RUN, 0, 0, DATA_W'(1)));
      c.push_back(make(CMD_RUN, 0, 0, DATA_W'(5)));
      cmds(c);
      reset_and_reload(RST_IDLE);
      chunk(between);
    end
  endtask
endclass
