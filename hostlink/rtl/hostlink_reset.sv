// hostlink_reset: releases the one asynchronous reset in step with one clock.
//
// rst_n going low resets everything at once, without waiting for a clock. rst_n going high
// reaches rst_n_sync on the second rising edge of clk after it, so every flip-flop of that clock
// leaves reset on the same edge. One instance per clock.
module hostlink_reset (
  input  logic clk,
  input  logic rst_n,        // the hostlink's reset input, asynchronous

  output logic rst_n_sync    // the same reset, released on an edge of clk
);

  logic meta;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      meta       <= 1'b0;
      rst_n_sync <= 1'b0;
    end else begin
      meta       <= 1'b1;
      rst_n_sync <= meta;
    end
  end

endmodule
