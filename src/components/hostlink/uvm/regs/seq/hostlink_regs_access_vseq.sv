// hostlink_regs_access_test: transfers that must be answered at once and change nothing, mixed
// at random with commands: every offset x a read, a write and a partial byte enable, with random
// bits above bit 4 of the address (they are not decoded). Left out: a full write of CMD3 (that is
// a push, sent as a command) and an RSP1 read (that takes a result, read as a result). An RSP0
// read is made only while a result is owed. A full write of CMD0, CMD1 or CMD2 changes what the
// next command carries, as on the CPU.
class hostlink_regs_access_vseq extends hostlink_regs_vseq_base;
  `uvm_object_utils(hostlink_regs_access_vseq)
  function new(string name = "hostlink_regs_access_vseq");
    super.new(name);
  endfunction

  task one_access();
    logic [31:0] rd;
    int unsigned w;
    regs_e       sel  = regs_e'($urandom_range(7));
    int unsigned kind = $urandom_range(2);            // 0 read, 1 write, 2 partial
    logic [3:0]  strb = kind == 0 ? 4'b0000 : kind == 1 ? 4'b1111 : 4'($urandom_range(14, 1));
    logic [31:0] addr = {27'($urandom), sel, 2'($urandom_range(3))};
    if (kind == 1 && sel == R_CMD3) return;            // a push
    if (kind == 0 && sel == R_RSP1) return;            // a take
    if (kind == 0 && sel == R_RSP0 && owed() == 0) return;
    access(addr, strb, $urandom, rd, w);
  endtask

  task body();
    unread_max = 4;
    repeat (n_cmds) begin
      if ($urandom_range(1)) one_access();
      send(rand_cmd(), rand_gap());
    end
    drain();
  endtask
endclass
