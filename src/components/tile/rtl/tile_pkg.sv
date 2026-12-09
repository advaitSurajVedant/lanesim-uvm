// tile_pkg: the tile's instruction format and row addressing, shared by the tile's modules and
// its testbench. src/components/tile/README.md is the specification; src/components/compiler/lanesim/isa.py must match it.
//
// One instruction = IW bits, 75 at the default AW of 10 (positions below at the default):
//
//   [74:71] op      which instruction (see op_e)
//   [70:55] tt      truth table: tt[i] is the LUT's output for input index i
//   [54:44] src3    row field: the 4 rows the LUT reads. src0 is the lowest bit of the index,
//   [43:33] src2               so for lane j the index is {src3[j], src2[j], src1[j], src0[j]}
//   [32:22] src1
//   [21:11] src0
//   [10:0]  dst     row field: the row the LUT writes
//
// AW, the row address bits, is chosen when the tile is built: the macro LANESIM_AW (make AW=<n>),
// default 10. No other file reads that macro. tile.sv stops the build for a value it does not take.
//
// A row field is {nb, addr}. addr picks one of 2**AW rows. nb only matters for flip-flop rows
// (addr >= ff_base), which come in pairs: nb = 0 means "the flip-flop's current value", nb = 1
// means "its next value". EDGE swaps the two, so the clock edge needs no copying.
package tile_pkg;

`ifdef LANESIM_AW
  localparam int AW    = `LANESIM_AW;   // row address bits, chosen by the build
`else
  localparam int AW    = 10;            // row address bits: 1,024 rows per tile
`endif
  localparam int ROWS  = 1 << AW;
  localparam int RW    = AW + 1;        // row field: {nb, addr}
  localparam int IW    = 4 + 16 + 5*RW; // instruction: 75 bits at AW = 10
  localparam int DEFAULT_LANES = 64;    // tests per tile: bit i of every row belongs to test i
  localparam int DEFAULT_PROG_DEPTH = ROWS;  // a program as deep as the rows, 1,024 at AW = 10

  // The compare of a row address with the first flip-flop row (tile_decode, tile_state) is split
  // into two halves of the address: the low CMP_LO_W bits and the high CMP_HI_W bits, each looked
  // up in tables of 2**half entries. 5 + 5 at AW = 10, 5 + 6 at 11, 6 + 6 at 12.
  localparam int CMP_LO_W = AW / 2;
  localparam int CMP_HI_W = AW - CMP_LO_W;

  typedef enum logic [3:0] {
    OP_NOP  = 4'h0,  // do nothing for one slot
    OP_LUT  = 4'h1,  // row[dst] = tt[{src3, src2, src1, src0}], in every lane
    OP_EDGE = 4'h2   // end of one simulated clock cycle: flip the bank, stop, raise done
    // 4'h3 TRACE, 4'h4 SEND, 4'h5 RECV are reserved for later versions of the tile.
  } op_e;

  typedef struct packed {
    logic          nb;    // next bank: 1 = flip-flop's next value, 0 = current value
    logic [AW-1:0] addr;
  } row_t;

  typedef struct packed {
    op_e         op;
    logic [15:0] tt;
    row_t        src3;
    row_t        src2;
    row_t        src1;
    row_t        src0;
    row_t        dst;
  } instr_t;

  // A row's physical address: where it is in the state memory once nb and the flip-flop bank
  // have been applied (the bank rule below).
  typedef logic [AW-1:0] phys_t;

  // The bank rule. Flip-flop rows come in pairs {2k, 2k+1} starting at ff_base (which is even).
  // Which row of a pair holds the current value depends on `bank`, which EDGE flips.
  function automatic phys_t phys_row(row_t r, logic [AW-1:0] ff_base, logic bank);
    logic in_ff;
    in_ff = (r.addr >= ff_base);
    return {r.addr[AW-1:1], r.addr[0] ^ (in_ff & (bank ^ r.nb))};
  endfunction

  // The state memory is 4 RAMs ("memory banks", not to be confused with the flip-flop bank
  // above). A physical row is split as
  //     memory bank = phys[2:1]
  //     offset      = {phys[AW-1:3], phys[0]}   (AW - 2 bits: 256 rows per memory bank at AW = 10)
  // so the two rows of a flip-flop pair (2k, 2k+1, differing only in bit 0) are in the same
  // memory bank, and the bank rule (which only flips bit 0) never moves a row to another one.
  localparam int N_BANKS = 4;
  localparam int BANK_AW = AW - 2;

  function automatic logic [1:0] bank_of(phys_t p);
    return p[2:1];
  endfunction

  function automatic logic [BANK_AW-1:0] offset_of(phys_t p);
    return {p[AW-1:3], p[0]};
  endfunction

  // The host's row port (tile_state). A read is answered ROW_RD_LAT clocks after row_re: stage P
  // registers the port, stage T the translated row, then the memory bank takes 2 clocks (its
  // array and its output register). A write lands in its memory bank 2 clocks after row_we.
  localparam int ROW_RD_LAT = 4;

  // Read-after-write distance. A LUT may read a row no sooner than MIN_DIST slots after the LUT
  // that writes it (parameter MIN_DIST of tile, 1 to 6). The tile forwards results MIN_DIST to 5
  // slots old; from 6 slots on the state memory has the row. A closer read sets error.
  localparam int DEFAULT_MIN_DIST = 4;
  localparam int FWD_REACH        = 5;    // the oldest result the tile can forward, in slots

  // Planted bugs, one bit each, for testbenches only (parameter BUGS of tile).
  localparam int TILE_BUG_RD_EARLY = 0;   // row port: row_rvalid and row_rdata one clock early
  localparam int TILE_BUG_NO_FWD4  = 1;   // no forwarding of a result 4 slots old
  localparam int TILE_BUG_NO_FWD5  = 2;   // no forwarding of a result 5 slots old
  localparam int TILE_BUG_NO_CHECK = 3;   // a read closer than MIN_DIST does not set error
  localparam int TILE_BUG_ROW_TOP  = 4;   // the top bit of a row's address is dropped on the way
                                          // to the state memory (the top bit of the offset)
  localparam int TILE_N_BUGS       = 5;

endpackage
