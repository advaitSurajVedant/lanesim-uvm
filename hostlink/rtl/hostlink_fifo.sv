// hostlink_fifo: a FIFO between two clocks, with valid/ready on each side.
//
// The writer and the reader each keep a binary pointer of AW + 1 bits (AW = log2(DEPTH)); the
// extra bit tells a full FIFO from an empty one. Each side sends its pointer to the other in Gray
// code through hostlink_sync. full is worked out in the write clock from the read pointer as it
// arrives there, and empty in the read clock from the write pointer, both by comparing Gray codes:
// empty when the two are equal, full when they differ in exactly the top two bits. Both are
// registered. A pointer that arrives 2 clocks late only makes the FIFO look fuller (to the
// writer) or emptier (to the reader) than it is, never the other way.
//
//   write clock   wbin, wgray, full, the memory write
//   read clock    rbin, rgray, empty, the memory read (combinational, from the word at rbin)
//
// full and empty reset to 1, so neither side takes or offers a word until its reset is released.
//
// BUG plants the FIFO bugs of hostlink_pkg (BUG_BINARY, BUG_FULL, BUG_EMPTY). 0 = none.
module hostlink_fifo
  import hostlink_pkg::*;
#(
  parameter int                WIDTH = 64,
  parameter int                DEPTH = 16,     // a power of two
  parameter logic [N_BUGS-1:0] BUG   = '0
) (
  // write side
  input  logic             wclk,
  input  logic             wrst_n,
  input  logic             w_valid,
  output logic             w_ready,
  input  logic [WIDTH-1:0] w_data,

  // read side
  input  logic             rclk,
  input  logic             rrst_n,
  output logic             r_valid,
  input  logic             r_ready,
  output logic [WIDTH-1:0] r_data
);

  localparam int AW = $clog2(DEPTH);
  typedef logic [AW:0] ptr_t;

  // The words. Datapath only: a word is read only after its write pointer has crossed, so the
  // memory has no reset.
  logic [WIDTH-1:0] mem [DEPTH];

  function automatic ptr_t to_gray(ptr_t b);
    return b ^ (b >> 1);
  endfunction

  function automatic ptr_t to_bin(ptr_t g);
    ptr_t b;
    for (int i = 0; i <= AW; i++) b[i] = ^(g >> i);
    return b;
  endfunction

  // write clock
  ptr_t wbin, wgray, wbin_next;
  ptr_t rq2;            // the read pointer, as it arrives in the write clock (Gray code)
  ptr_t rq2_bin;
  logic full, full_next, push;

  // read clock
  ptr_t rbin, rgray, rbin_next;
  ptr_t wq2;            // the write pointer, as it arrives in the read clock (Gray code)
  ptr_t wq2_bin;
  logic empty, empty_next, pop;

  // ---- Write clock -----------------------------------------------------------------------------

  assign w_ready   = !full;
  assign push      = w_valid && !full;
  assign wbin_next = wbin + ptr_t'(push);
  assign rq2_bin   = BUG[BUG_BINARY] ? rq2 : to_bin(rq2);
  // as specified: Gray codes compared. With a FIFO bug planted: binary pointers subtracted
  assign full_next = (BUG[BUG_BINARY] || BUG[BUG_FULL])
                   ? (wbin_next - rq2_bin) == ptr_t'(BUG[BUG_FULL] ? DEPTH + 1 : DEPTH)
                   : to_gray(wbin_next) == (rq2 ^ {2'b11, (AW - 1)'(0)});

  always_ff @(posedge wclk or negedge wrst_n) begin
    if (!wrst_n) begin
      wbin  <= '0;
      wgray <= '0;
      full  <= 1'b1;
    end else begin
      wbin  <= wbin_next;
      wgray <= BUG[BUG_BINARY] ? wbin_next : to_gray(wbin_next);
      full  <= full_next;
    end
  end

  always_ff @(posedge wclk) begin
    if (push) mem[wbin[AW-1:0]] <= w_data;
  end

  hostlink_sync #(.W(AW + 1)) u_rsync (.clk(wclk), .rst_n(wrst_n), .d(rgray), .q(rq2));

  // ---- Read clock ------------------------------------------------------------------------------

  assign r_valid    = !empty;
  assign r_data     = mem[rbin[AW-1:0]];
  assign pop        = r_ready && !empty;
  assign rbin_next  = rbin + ptr_t'(pop);
  assign wq2_bin    = BUG[BUG_BINARY] ? wq2 : to_bin(wq2);
  assign empty_next = (BUG[BUG_BINARY] || BUG[BUG_EMPTY])
                    ? (wq2_bin == rbin_next) || (BUG[BUG_EMPTY] && (wq2_bin - rbin_next) == ptr_t'(1))
                    : to_gray(rbin_next) == wq2;

  always_ff @(posedge rclk or negedge rrst_n) begin
    if (!rrst_n) begin
      rbin  <= '0;
      rgray <= '0;
      empty <= 1'b1;
    end else begin
      rbin  <= rbin_next;
      rgray <= BUG[BUG_BINARY] ? rbin_next : to_gray(rbin_next);
      empty <= empty_next;
    end
  end

  hostlink_sync #(.W(AW + 1)) u_wsync (.clk(rclk), .rst_n(rrst_n), .d(wgray), .q(wq2));

endmodule
