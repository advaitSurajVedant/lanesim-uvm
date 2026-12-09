// cluster_pkg: the cluster's load kinds, exchange entry and tile number, shared by the cluster's
// modules and its testbench. src/components/cluster/README.md is the specification; src/components/compiler/lanesim/split.py
// must match it.
//
// One exchange entry = 2 x (TW + RW) bits, 30 at AW = 10 (tile_pkg::AW, set by the build):
//
//   [29:26] src_tile   the tile to read
//   [25:15] src_row    row field {nb, addr} to read there
//   [14:11] dst_tile   the tile to write
//   [10:0]  dst_row    row field to write there
//
// A row field is the tile's (tile_pkg::row_t). The exchange copies one entry per clock.
//
// The load word of a copy entry (LOAD_XCHG) has fixed positions, sized for the largest machine;
// the cluster takes the low RW bits of each row field and the low TW bits of each tile:
//
//   load_wdata[15:0]   src_row      load_wdata[47:32]  dst_row
//   load_wdata[25:16]  src_tile     load_wdata[57:48]  dst_tile
package cluster_pkg;
  import tile_pkg::*;

  localparam int TW        = 4;           // tile number bits, on every port, whatever TILES is
  localparam int MAX_TILES = 1 << TW;
  localparam int LW        = IW;          // 75 at AW = 10: load word, the longest one is an instruction
  localparam int LAW       = AW;          // 10 at AW = 10: load address, a table is at most 2^LAW deep
  localparam int XLW       = LAW + 1;     // 11 at AW = 10: the exchange length, 0 to 2^LAW entries
  localparam int DEFAULT_XCHG_DEPTH = 1 << LAW;  // 1,024 at AW = 10: as deep as the load address reaches

  typedef logic [TW-1:0] tile_t;

  typedef enum logic [1:0] {
    LOAD_PROG     = 2'd0,   // one instruction of tile load_tile, at load_addr
    LOAD_FF_BASE  = 2'd1,   // first flip-flop row of tile load_tile, AW bits (10)
    LOAD_XCHG     = 2'd2,   // one exchange entry, at load_addr, in the copy entry's load word
    LOAD_XCHG_LEN = 2'd3    // number of exchange entries, XLW bits (11)
  } load_sel_e;

  typedef struct packed {
    tile_t src_tile;
    row_t  src_row;
    tile_t dst_tile;
    row_t  dst_row;
  } xchg_entry_t;

  localparam int XW = $bits(xchg_entry_t);   // 30 at AW = 10

  // The copy entry's load word: the source in the low half, the destination in the high half,
  // each a row field and a tile at fixed positions.
  localparam int XL_HALF   = 32;          // bits of one half: the source, then the destination
  localparam int XL_ROW    = 0;           // a row field's lowest bit in its half
  localparam int XL_ROW_W  = 16;          // bits of the row field position; RW of them are used
  localparam int XL_TILE   = 16;          // a tile's lowest bit in its half
  localparam int XL_TILE_W = 10;          // bits of the tile position; TW of them are used
  localparam int XL_W      = 2 * XL_HALF; // 64: the load word must hold both halves

  // The exchange entry a LOAD_XCHG word carries: the low RW and TW bits of its four fields.
  function automatic xchg_entry_t xchg_entry(logic [LW-1:0] w);
    xchg_entry_t e;
    e.src_tile = w[XL_TILE +: TW];
    e.src_row  = w[XL_ROW +: RW];
    e.dst_tile = w[XL_HALF + XL_TILE +: TW];
    e.dst_row  = w[XL_HALF + XL_ROW +: RW];
    return e;
  endfunction

  // Clocks from an exchange read to the write of the same row: the tile's row read latency
  // (tile_pkg::ROW_RD_LAT), then 1 in the exchange's data register.
  localparam int XCHG_LAG = ROW_RD_LAT + 1;

  // Clocks from the host's row_re to row_rvalid: the tile's row read latency, then 1 in the
  // exchange's output register.
  localparam int HOST_RD_LAT = ROW_RD_LAT + 1;

  // The fixed part C of a run's length, L + 9 + X + S + C clocks of busy: 1 clock in which the
  // last tile's done is seen, then after the X + S read slots 1 + XCHG_LAG for the end marker
  // (its own slot and the XCHG_LAG clocks of the copy pipeline).
  localparam int RUN_C = 2 + XCHG_LAG;

  // Planted bugs, one bit each, for the testbench only (parameter BUGS of cluster).
  localparam int BUG_SKIP_LAST   = 0;   // the exchange skips its last entry
  localparam int BUG_NO_STALL    = 1;   // the exchange never stalls
  localparam int BUG_FIRST_END   = 2;   // the exchange starts when the first tile ends
  localparam int BUG_NO_HOLD     = 3;   // the table entry in the read slot is not held on a stall
  localparam int BUG_ERR_AT_DONE = 4;   // a tile's error is taken only in the clock of its done
  localparam int N_BUGS          = 5;

endpackage
