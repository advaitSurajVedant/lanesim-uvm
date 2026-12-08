// system_pkg: the planted wiring bugs of lanesim, system and system_cluster, and the layout of the
// sizes word lanesim gives hostlink_regs as SIZES. src/rtl/README.md is the specification.
//
// Bit k of the BUGS parameter switches bug k on. Bits 0 to 2 are in system (between the hostlink
// and the cluster), bits 3, 4 and 9 in system_cluster (between the cluster and the tiles), bits 5
// to 8 in lanesim (around the cpu). lanesim passes its BUGS down to system, and system to
// system_cluster; each module uses only its own bits. BUGS = 0 (the default) is the machine as
// specified. Only testbenches change it (src/uvm/README.md).
package system_pkg;

  localparam int BUG_TILE_SWAP      = 0;  // row_tile[1] and row_tile[0] swapped on the way to the cluster
  localparam int BUG_SEL_LOW        = 1;  // load_sel[1] tied low on the way to the cluster
  localparam int BUG_DONE_BUSY      = 2;  // the hostlink's done input taken from the cluster's busy
  localparam int BUG_RDATA_SWAP     = 3;  // the row read data of tiles 0 and 1 swapped on the way to the cluster
  localparam int BUG_FF_BASE_0      = 4;  // every tile gets tile 0's first flip-flop row
  localparam int BUG_READY_HIGH     = 5;  // the cpu's bus_ready tied high
  localparam int BUG_ADDR4_LOW      = 6;  // bus_addr[4] tied low on the way to hostlink_regs
  localparam int BUG_IMG_VALID_HIGH = 7;  // the cpu's in_valid tied high
  localparam int BUG_PASS_FAIL      = 8;  // the pass and fail pins swapped
  localparam int BUG_ERROR_LOW      = 9;  // tile 0's error tied low on the way to the cluster
  localparam int N_BUGS             = 10;

  // SIZES (src/rtl/README.md, lanesim): the machine's sizes in one 32-bit word. The compiler
  // writes the same layout as an image's sizes word; the firmware compares the two.
  localparam int SZ_W       = 32;
  localparam int SZ_TILES   = 0;    // 10:0   tiles, 1 to 1,024
  localparam int SZ_TILES_W = 11;
  localparam int SZ_AW      = 12;   // 15:12  row address bits
  localparam int SZ_AW_W    = 4;
  localparam int SZ_PROG    = 16;   // 20:16  log2 of the program depth
  localparam int SZ_XCHG    = 24;   // 28:24  log2 of the copy table depth
  localparam int SZ_LOG_W   = 5;

  // The sizes word of a machine. Each depth must be a power of two (lanesim checks it); the
  // word holds its log2. Bits outside the four fields are 0.
  function automatic logic [SZ_W-1:0] sizes_word(int tiles, int aw, int prog_depth, int xchg_depth);
    logic [SZ_W-1:0] w;
    w = '0;
    w[SZ_TILES +: SZ_TILES_W] = SZ_TILES_W'(tiles);
    w[SZ_AW    +: SZ_AW_W]    = SZ_AW_W'(aw);
    w[SZ_PROG  +: SZ_LOG_W]   = SZ_LOG_W'($clog2(prog_depth));
    w[SZ_XCHG  +: SZ_LOG_W]   = SZ_LOG_W'($clog2(xchg_depth));
    return w;
  endfunction

endpackage
