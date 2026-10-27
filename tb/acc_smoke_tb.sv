// acc_smoke_tb: the smallest test that the tile works. No UVM.
//
// Loads the compiled accumulator, then runs 64 tests at once for 20 simulated cycles:
// lane i resets in cycle 0, then adds in = i % 16 every cycle with en = 1, except that lanes
// 48..63 hold (en = 0) on every third cycle. A plain SystemVerilog model computes what each
// lane's sum and carry must be, and every lane is checked every cycle.
//
//   make compile DESIGN=acc && make smoke
module acc_smoke_tb;
  import lanesim_pkg::*;
  import design_map_pkg::*;

  localparam int LANES  = DEFAULT_LANES;
  localparam int CYCLES = 20;

  logic clk, rst_n;
  initial begin
    clk   = 1'b0;
    rst_n = 1'b0;
  end
  always #5 clk = ~clk;

  logic                   prog_we = 1'b0;
  logic [9:0]             prog_addr = '0;
  instr_t                 prog_wdata;
  logic                   row_we = 1'b0;
  row_t                   row_addr = '0;
  logic [LANES-1:0]       row_wdata = '0, row_rdata;
  logic                   start = 1'b0, busy, done, error;
  logic [31:0]            cycles;

  lanesim_tile_v0 #(.LANES(LANES)) dut (
    .clk, .rst_n, .cfg_ff_base(AW'(FF_BASE)),
    .prog_we, .prog_addr, .prog_wdata,
    .row_we, .row_addr, .row_wdata, .row_rdata,
    .start, .busy, .done, .error, .cycles
  );

  // ---- Host-port helpers: drive on the falling edge, the tile acts on the rising edge -------
  task automatic write_row(input logic [10:0] f, input logic [LANES-1:0] v);
    @(negedge clk);
    row_we = 1'b1; row_addr = f; row_wdata = v;
    @(negedge clk);
    row_we = 1'b0;
  endtask

  task automatic read_row(input logic [10:0] f, output logic [LANES-1:0] v);
    @(negedge clk);
    row_addr = f;
    #1 v = row_rdata;
  endtask

  task automatic run_one_cycle();
    @(negedge clk) start = 1'b1;
    @(negedge clk) start = 1'b0;
    do @(negedge clk); while (!done);
  endtask

  // ---- The test ----------------------------------------------------------------------------
  logic [79:0]      words [1024];
  logic [LANES-1:0] in_row [N_IN];
  logic [LANES-1:0] out_row [N_OUT];
  logic [3:0]       model_sum [LANES];
  logic [3:0]       sums [LANES];
  string            prog_file;
  int               errors = 0;

  initial begin
    if (!$value$plusargs("PROG=%s", prog_file)) prog_file = "build/acc/prog.hex";
    $readmemh(prog_file, words, 0, N_INSTR - 1);
    repeat (3) @(negedge clk);
    rst_n = 1'b1;

    // 1. Load the program.
    for (int i = 0; i < N_INSTR; i++) begin
      @(negedge clk);
      prog_we = 1'b1; prog_addr = 10'(i); prog_wdata = words[i][IW-1:0];
    end
    @(negedge clk) prog_we = 1'b0;

    // 2. Constants and the starting value of every flip-flop (both banks).
    for (int k = 0; k < N_INIT; k++) write_row(INIT_FIELD[k], INIT_VALUE[k] ? '1 : '0);

    $display("cycle | lane 0 (in=0) | lane 1 (in=1) | lane 5 (in=5) | lane 50 (in=2, holds)");
    for (int c = 0; c < CYCLES; c++) begin
      // 3. Build this cycle's inputs, one row per input bit, bit i = lane i.
      for (int k = 0; k < N_IN; k++) in_row[k] = '0;
      for (int lane = 0; lane < LANES; lane++) begin
        logic       rst, en;
        logic [3:0] in;
        rst = (c == 0);
        en  = !(lane >= 48 && c % 3 == 2);
        in  = 4'(lane % 16);
        in_row[IN_rst_LSB][lane] = rst;
        in_row[IN_en_LSB][lane]  = en;
        for (int b = 0; b < 4; b++) in_row[IN_in_LSB + b][lane] = in[b];
      end
      for (int k = 0; k < N_IN; k++) write_row(IN_FIELD[k], in_row[k]);

      // 4. Run the program once: one simulated clock cycle of the accumulator.
      run_one_cycle();

      // 5. Read the outputs (values as of the clock edge) and check every lane.
      for (int k = 0; k < N_OUT; k++) read_row(OUT_FIELD[k], out_row[k]);
      for (int lane = 0; lane < LANES; lane++) begin
        logic [3:0] in, got_sum;
        logic       rst, en, got_carry, want_carry;
        logic [2:0] got_fail;
        rst = in_row[IN_rst_LSB][lane];
        en  = in_row[IN_en_LSB][lane];
        for (int b = 0; b < 4; b++) in[b] = in_row[IN_in_LSB + b][lane];
        for (int b = 0; b < 4; b++) got_sum[b] = out_row[OUT_sum_LSB + b][lane];
        sums[lane] = got_sum;
        got_carry = out_row[OUT_carry_LSB][lane];
        for (int b = 0; b < 3; b++) got_fail[b] = out_row[OUT_fail_LSB + b][lane];
        if (c == 0) model_sum[lane] = 4'd0;      // the tile's flip-flops start at 0
        want_carry = ({1'b0, model_sum[lane]} + {1'b0, in}) > 5'd15;
        if (got_sum !== model_sum[lane] || got_carry !== want_carry || got_fail !== 3'b000) begin
          errors++;
          if (errors <= 10)
            $display("MISMATCH cycle %0d lane %0d: sum %0d (want %0d) carry %0b (want %0b) fail %03b",
                     c, lane, got_sum, model_sum[lane], got_carry, want_carry, got_fail);
        end
        // the clock edge
        if (rst)     model_sum[lane] = 4'd0;
        else if (en) model_sum[lane] = model_sum[lane] + in;
      end
      $display("%5d | sum %2d        | sum %2d        | sum %2d        | sum %2d",
               c, sums[0], sums[1], sums[5], sums[50]);
    end

    if (error) begin
      errors++;
      $display("tile raised its error flag");
    end
    $display("%0d simulated cycles x %0d lanes, %0d instructions per cycle: %s",
             cycles, LANES, N_INSTR, errors == 0 ? "SMOKE TEST PASSED" : "SMOKE TEST FAILED");
    $finish;
  end
endmodule
