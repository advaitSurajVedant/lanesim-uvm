// v1_lockstep_tb: v1 against v0 on random programs, no UVM. `make lockstep`
//
// Both tiles hang off the same host signals, so they get exactly the same program, rows and
// start pulses. After every run the bench reads every row the program uses from both and compares
// them, along with done, error and the cycle counter. It is quick to build (seconds), which makes
// it the first thing to run after touching the RTL; the UVM environment (uvm/isa/isa_uvm_pkg.sv) does
// the same job with coverage, directed tests and reports.
//
//   +PROGS=n    random programs (default 200)
//   +RUNS=n     runs (simulated cycles) per program (default 4)
//   +verilator+seed+n   seed for $urandom
//
// Build with +define+V1_BYPASS=0 (or a 3-bit mask) to switch v1's bypass paths off: the bench must then find mismatches
// (`make mutant-lockstep`). A bench that cannot see that bug would not be worth passing.
// Build with +define+LOCK_V2 to put v2 in v1's place: the programs then keep v2's bank rule, and
// +define+V2_FWD=<5-bit mask> switches v2's forwarding paths off (`make mutant-lockstep-v2`).
`ifndef V1_BYPASS
  `define V1_BYPASS 3'b111
`endif
`ifndef V2_FWD
  `define V2_FWD 5'b11111
`endif

module v1_lockstep_tb;
  import lanesim_pkg::*;
  import isa_gen_pkg::*;

  localparam int LANES = DEFAULT_LANES;

  logic clk = 1'b0;
  always #5 clk = ~clk;

  logic             rst_n;
  logic [AW-1:0]    ff_base;
  logic             prog_we;
  logic [9:0]       prog_addr;
  instr_t           prog_wdata;
  logic             row_we, row_re;
  row_t             row_addr;
  logic [LANES-1:0] row_wdata;
  logic             start;

  logic [LANES-1:0] rdata  [2];
  logic             rvalid [2], busy [2], done [2], error [2];
  logic [31:0]      cycles [2];

  lanesim_tile_v0_sync u_v0 (
    .clk, .rst_n, .cfg_ff_base(ff_base), .prog_we, .prog_addr, .prog_wdata,
    .row_we, .row_re, .row_addr, .row_wdata, .row_rdata(rdata[0]), .row_rvalid(rvalid[0]),
    .start, .busy(busy[0]), .done(done[0]), .error(error[0]), .cycles(cycles[0])
  );

`ifdef LOCK_V2
  localparam string DUT = "v2";
  localparam int unsigned BANKS = 4;
  lanesim_tile_v2 #(.FWD(`V2_FWD)) u_v2 (
`else
  localparam string DUT = "v1";
  localparam int unsigned BANKS = 1;
  lanesim_tile_v1 #(.BYPASS(`V1_BYPASS)) u_v1 (
`endif
    .clk, .rst_n, .cfg_ff_base(ff_base), .prog_we, .prog_addr, .prog_wdata,
    .row_we, .row_re, .row_addr, .row_wdata, .row_rdata(rdata[1]), .row_rvalid(rvalid[1]),
    .start, .busy(busy[1]), .done(done[1]), .error(error[1]), .cycles(cycles[1])
  );

  int unsigned n_bad = 0, n_rows = 0, n_runs = 0, n_progs = 0;
  longint unsigned clocks [2] = '{0, 0};
  longint unsigned instrs = 0;

  task automatic fail(string msg);
    n_bad++;
    if (n_bad <= 20) $display("MISMATCH: %s", msg);
  endtask

  task automatic write_row(row_t f, logic [LANES-1:0] v);
    @(negedge clk);
    row_we <= 1'b1; row_addr <= f; row_wdata <= v;
    @(negedge clk);
    row_we <= 1'b0;
  endtask

  task automatic load(isa_prog p);
    ff_base = AW'(p.ff_base);
    foreach (p.words[i]) begin
      @(negedge clk);
      prog_we <= 1'b1; prog_addr <= 10'(i); prog_wdata <= p.words[i];
    end
    @(negedge clk);
    prog_we <= 1'b0;
    foreach (p.init_fields[i]) write_row(p.init_fields[i], p.init_values[i]);
  endtask

  // Start, then wait until both tiles are done; count each one's clocks.
  task automatic run(isa_prog p);
    int unsigned t [2] = '{0, 0};
    bit          fin [2] = '{0, 0};
    foreach (p.in_fields[i]) write_row(p.in_fields[i], isa_prog::rand_row());
    @(negedge clk) start <= 1'b1;
    @(negedge clk) start <= 1'b0;
    while (!(fin[0] && fin[1])) begin
      for (int k = 0; k < 2; k++) begin
        if (!fin[k]) t[k]++;
        if (done[k]) fin[k] = 1'b1;
      end
      if (t[1] > 5000) begin
        fail($sformatf("%s: a tile never finished", p.name));
        break;
      end
      @(negedge clk);
    end
    n_runs++;
    clocks[0] += t[0];
    clocks[1] += t[1];
    if (error[0] !== error[1]) fail($sformatf("%s: error v0 %0b %s %0b", p.name, error[0], DUT, error[1]));
    if (cycles[0] !== cycles[1]) fail($sformatf("%s: cycles v0 %0d %s %0d", p.name, cycles[0], DUT, cycles[1]));
  endtask

  task automatic compare_rows(isa_prog p);
    foreach (p.check_fields[i]) begin
      @(negedge clk);
      row_re <= 1'b1; row_addr <= p.check_fields[i];
      @(negedge clk);
      row_re <= 1'b0;
      @(negedge clk);
      if (!(rvalid[0] && rvalid[1])) fail("rvalid did not come 2 clocks after row_re");
      n_rows++;
      if (rdata[0] !== rdata[1])
        fail($sformatf("%s run %0d: row %0d%s v0 %h %s %h", p.name, n_runs,
                       p.check_fields[i].addr, p.check_fields[i].nb ? "n" : "", rdata[0], DUT, rdata[1]));
    end
  endtask

  initial begin
    int unsigned progs = 200, runs = 4;
    void'($value$plusargs("PROGS=%d", progs));
    void'($value$plusargs("RUNS=%d", runs));
    {prog_we, row_we, row_re, start} = '0;
    rst_n = 1'b0;
    repeat (3) @(negedge clk);
    rst_n = 1'b1;

    for (int unsigned n = 0; n < progs; n++) begin
      isa_prog p = new();
      p.name = $sformatf("prog%0d", n);
      p.banks = BANKS;
      if (!p.randomize()) $fatal(1, "randomize failed");
      p.build();
      load(p);
      n_progs++;
      foreach (p.words[i]) instrs += runs;
      for (int unsigned r = 0; r < runs; r++) begin
        run(p);
        compare_rows(p);
      end
      if (n_bad > 20) break;
    end

    $display("lockstep: %0d programs, %0d runs, %0d row reads compared, %0d mismatches",
             n_progs, n_runs, n_rows, n_bad);
    $display("lockstep: %s vs v0, clocks per instruction, start to done: v0 %0.2f, %s %0.2f",
             DUT, real'(clocks[0]) / instrs, DUT, real'(clocks[1]) / instrs);
    if (n_bad == 0) $display("LOCKSTEP PASSED");
    else            $display("LOCKSTEP FAILED");
    $finish;
  end
endmodule
