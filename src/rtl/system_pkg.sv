// system_pkg: the planted wiring bugs of system and system_cluster. src/rtl/README.md is the
// specification.
//
// Bit k of the BUGS parameter switches bug k on. Bits 0 to 2 are in system (between the hostlink
// and the cluster), bits 3 and 4 in system_cluster (between the cluster and the tiles); system
// passes its BUGS down. BUGS = 0 (the default) is the system as specified. Only testbenches change
// it (src/uvm/README.md).
package system_pkg;

  localparam int BUG_TILE_SWAP  = 0;  // row_tile[1] and row_tile[0] swapped on the way to the cluster
  localparam int BUG_SEL_LOW    = 1;  // load_sel[1] tied low on the way to the cluster
  localparam int BUG_DONE_BUSY  = 2;  // the hostlink's done input taken from the cluster's busy
  localparam int BUG_RDATA_SWAP = 3;  // the row read data of tiles 0 and 1 swapped on the way to the cluster
  localparam int BUG_FF_BASE_0  = 4;  // every tile gets tile 0's first flip-flop row
  localparam int N_BUGS         = 5;

endpackage
