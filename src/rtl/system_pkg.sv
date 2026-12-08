// system_pkg: the planted wiring bugs of lanesim, system and system_cluster. src/rtl/README.md is
// the specification.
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

endpackage
