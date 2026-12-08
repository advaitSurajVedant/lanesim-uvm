// hostlink_regs_reset_test: resets with the bus idle, during a waiting push and during a waiting
// read, each followed by exact traffic.
//   1. idle: between commands, 4 times
//   2. a push waiting on a full command FIFO behind a RUN of long runs, 1 to 30 clocks into the
//      wait, 6 times; half with the cluster on its own reset (its run goes on)
//   3. an RSP0 or RSP1 read waiting for a RUN's result, 1 to 30 clocks into the wait, 6 times
//   4. a reset pulse of half a host clock during a waiting push and a waiting read
class hostlink_regs_reset_vseq extends hostlink_regs_vseq_base;
  `uvm_object_utils(hostlink_regs_reset_vseq)
  function new(string name = "hostlink_regs_reset_vseq");
    super.new(name);
  endfunction

  // exact traffic after a reset
  task after();
    traffic(20);
    send(make_run(2));
    drain();
  endtask

  // Wait until a transfer of the given kind has waited n clocks on the bus.
  task wait_on_bus(bit push, int unsigned n);
    virtual hostlink_regs_if b = rcfg().bvif;
    int unsigned k = 0;
    while (k < n) begin
      @(posedge b.host_clk);
      if (b.bus_valid === 1'b1 && b.bus_ready !== 1'b1 &&
          (push ? (b.bus_wstrb == 4'b1111 && regs_e'(b.bus_addr[4:2]) == R_CMD3)
                : (b.bus_wstrb == 4'b0000 && regs_e'(b.bus_addr[4:2]) inside {R_RSP0, R_RSP1}))) k++;
      else k = 0;
    end
  endtask

  task body();
    hostlink_regs_cfg c = rcfg();
    int unsigned r0 = c.run_min, r1 = c.run_max;
    logic [63:0] r;
    unread_max = 24;

    // 1. idle
    repeat (4) begin
      traffic(10);
      drain();
      pulse_reset();
      after();
    end

    // 2. a waiting push
    for (int i = 0; i < 6; i++) begin
      c.cluster_reset = i % 2 == 0;
      c.run_min = 100; c.run_max = 200;
      fork
        begin
          send(make_run(3));
          repeat (40) send(rand_cmd_of(CMD_WRITE));
        end
        begin
          wait_on_bus(1'b1, 1 + 5 * i);
          pulse_reset(i < 5 ? 3.0 : 0.5);
        end
      join
      c.run_min = 1; c.run_max = 10;
      after();
    end
    c.cluster_reset = 1'b1;

    // 3. a waiting read
    for (int i = 0; i < 6; i++) begin
      c.run_min = 60; c.run_max = 100;
      fork
        begin
          send(make_run(1));
          read_result(r, i % 2);
        end
        begin
          wait_on_bus(1'b0, 1 + 5 * i);
          pulse_reset(i < 5 ? 3.0 : 0.5);
        end
      join
      c.run_min = 1; c.run_max = 10;
      after();
    end
    c.run_min = r0; c.run_max = r1;
  endtask
endclass
