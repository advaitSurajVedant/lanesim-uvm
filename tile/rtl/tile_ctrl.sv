// tile_ctrl: run control and the status the host sees.
//
// A run starts on `start` while idle and ends when EDGE reaches WB: the flip-flop bank flips,
// the cycle counter goes up, `done` pulses for one clock and the tile is idle again. A run that
// reaches the last word of program memory without an EDGE ends the same way, but sets `error`
// and leaves the bank and the counter alone. `error` is also set by an unknown opcode, by a LUT
// that reads a source outside its memory bank and by a LUT that reads a row fewer than MIN_DIST
// slots after it was written (tile_read); it stays set until reset.
module tile_ctrl (
  input  logic        clk,
  input  logic        rst_n,

  input  logic        start,          // host: run the program (ignored while busy)
  output logic        busy,
  output logic        done,
  output logic        error,
  output logic [31:0] cycles,         // EDGEs executed since reset
  output logic        bank,           // which row of each flip-flop pair is current

  input  logic        dec1_unknown,   // DEC1 holds an unknown opcode
  input  logic        dec2_bad_bank,  // DEC2 holds a LUT with a source outside its memory bank
  input  logic        wb_close,       // WB holds a LUT that read a row too soon
  input  logic        wb_valid,
  input  logic        wb_edge,        // WB holds EDGE
  input  logic        wb_stop,        // WB holds the last word of program memory, and it is not EDGE

  output logic [31:0] cycles_next     // cycles + 1, worked out ahead of time (checked by tile_sva)
);

  // The cycle counter goes up by one at each EDGE, at least 10 clocks apart, so its next value is
  // worked out ahead, one byte per clock (4 clocks), instead of with a 32-bit adder in front of it.
  logic [8:0]  cycles_n0;
  logic [16:0] cycles_n1;
  logic [24:0] cycles_n2;

  always_ff @(posedge clk) begin
    cycles_n0   <= {1'b0, cycles[7:0]} + 9'd1;
    cycles_n1   <= {{1'b0, cycles[15:8]}  + 9'(cycles_n0[8]), cycles_n0[7:0]};
    cycles_n2   <= {{1'b0, cycles[23:16]} + 9'(cycles_n1[16]), cycles_n1[15:0]};
    cycles_next <= {cycles[31:24] + 8'(cycles_n2[24]), cycles_n2[23:0]};
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      busy   <= 1'b0;
      done   <= 1'b0;
      error  <= 1'b0;
      bank   <= 1'b0;
      cycles <= '0;
    end else begin
      done <= 1'b0;

      if (!busy && start) busy <= 1'b1;

      if (dec1_unknown)  error <= 1'b1;                // runs as a NOP, flagged
      if (dec2_bad_bank) error <= 1'b1;                // its result is undefined, flagged
      if (wb_close)      error <= 1'b1;                // the same

      if (wb_valid && wb_edge) begin
        bank   <= ~bank;
        busy   <= 1'b0;
        done   <= 1'b1;
        cycles <= cycles_next;
      end else if (wb_valid && wb_stop) begin
        error  <= 1'b1;
        busy   <= 1'b0;
        done   <= 1'b1;
      end
    end
  end

endmodule
