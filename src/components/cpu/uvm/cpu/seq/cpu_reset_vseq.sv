// cpu_reset_test: rst_n low while the core is idle (stopped by a trap), during a RAM access and
// during an external transfer that waits for bus_ready. After each, the program runs again and
// must end in pass.
class cpu_reset_vseq extends cpu_vseq_base;
  `uvm_object_utils(cpu_reset_vseq)
  function new(string name = "cpu_reset_vseq");
    super.new(name);
  endfunction

  // Run until a falling edge where the core asks for a transfer of region r (and, for the
  // external bus, has waited 2 clocks or more), then reset there.
  task reset_in(map_region_e r, int unsigned min_clocks);
    int unsigned n = 0, waited = 0;
    if (vif().rst_n === 1'b1) begin
      reset_on();
      clocks(3);
    end
    reset_off();
    forever begin
      @(negedge vif().clk);
      n++;
      waited = vif().bus_valid === 1'b1 && vif().bus_ready !== 1'b1 ? waited + 1 : 0;
      if (n >= min_clocks && vif().core_valid === 1'b1 &&
          cpu_model::region(vif().core_addr) == r && (r != MAP_EXT || waited >= 2)) break;
      if (n > p_sequencer.cfg.max_clocks) begin
        `uvm_error("STUCK", $sformatf("no %s request seen in %0d clocks", r.name(), n))
        break;
      end
    end
    reset_now();
    clocks(3);
  endtask

  task body();
    // idle: the core stopped after a trap
    load("cpu_fault");
    for (int unsigned m = 3; m <= 5; m++) begin
      rerun(END_TRAP, m);
      rerun(END_PASS);
    end
    // in a RAM access, then in a waiting external transfer, at random points of the program
    load("cpu_ext");
    waits(5, 20);
    for (int i = 0; i < 6; i++) begin
      mailbox(0, $urandom, 40);
      reset_in(i % 2 == 0 ? MAP_RAM : MAP_EXT, $urandom_range(2000, 20));
      run(END_PASS);
    end
    waits(0, 0);
  endtask
endclass
