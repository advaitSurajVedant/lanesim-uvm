// hostlink_sync: carries one Gray-coded FIFO pointer into the destination clock through 2
// flip-flops.
//
// Only one bit of a Gray-coded pointer changes per step, so a value sampled during a change is
// either the old pointer or the new one. The first flip-flop may go metastable; the second gives
// it one clock to settle.
module hostlink_sync #(
  parameter int W = 5
) (
  input  logic         clk,      // the destination clock
  input  logic         rst_n,    // the destination clock's reset

  input  logic [W-1:0] d,        // the pointer, in the source clock
  output logic [W-1:0] q         // the pointer, 2 destination clocks later
);

  logic [W-1:0] meta;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      meta <= '0;
      q    <= '0;
    end else begin
      meta <= d;
      q    <= meta;
    end
  end

endmodule
