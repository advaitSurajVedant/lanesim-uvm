// hostlink_rbuf: the return buffer. A FIFO on the cluster clock, RB_DEPTH words of 64 bits,
// between the cluster's answers and the result FIFO.
//
// The executor writes one result per clock at most: the row of a READ or the result of a RUN. It
// writes only into a slot it reserved when it issued the command, so the buffer is never written
// when full and has no ready signal. The oldest result goes to the result FIFO on a clock where
// that FIFO has room; rbuf_pop tells the executor that a slot is free again.
//
//   registers   wptr, rptr (AW + 1 bits each), rbuf_valid (the buffer holds a result)
//   memory      RB_DEPTH words, written on the clock edge, read combinationally at rptr
//
// BUG plants BUG_DROP of hostlink_pkg: the oldest result leaves even when the result FIFO is full,
// so it is lost. 0 = none.
module hostlink_rbuf
  import hostlink_pkg::*;
#(
  parameter logic [N_BUGS-1:0] BUG = '0
) (
  input  logic             clk,             // the cluster clock
  input  logic             rst_n,           // its reset, released in step with it

  // executor: one result per clock, into a reserved slot
  input  logic             exec_rb_valid,
  input  logic [RSP_W-1:0] exec_rb_data,
  output logic             rbuf_pop,        // a result left for the result FIFO on this clock

  // result FIFO, write side
  output logic             rbuf_valid,
  input  logic             rspq_ready,
  output logic [RSP_W-1:0] rbuf_data
);

  localparam int AW = $clog2(RB_DEPTH);
  typedef logic [AW:0] ptr_t;

  // The results. Datapath only: a word is read only while rbuf_valid says it was written, so
  // the memory has no reset.
  logic [RSP_W-1:0] mem [RB_DEPTH];

  ptr_t wptr, rptr, wptr_next, rptr_next;

  assign rbuf_pop  = rbuf_valid && (rspq_ready || BUG[BUG_DROP]);
  assign rbuf_data = mem[rptr[AW-1:0]];
  assign wptr_next = wptr + ptr_t'(exec_rb_valid);
  assign rptr_next = rptr + ptr_t'(rbuf_pop);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      wptr       <= '0;
      rptr       <= '0;
      rbuf_valid <= 1'b0;
    end else begin
      wptr       <= wptr_next;
      rptr       <= rptr_next;
      rbuf_valid <= wptr_next != rptr_next;
    end
  end

  always_ff @(posedge clk) begin
    if (exec_rb_valid) mem[wptr[AW-1:0]] <= exec_rb_data;
  end

endmodule
