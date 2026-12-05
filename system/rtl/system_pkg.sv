// system_pkg: the planted wiring bugs of system. system/README.md is the specification.
//
// Bit k of the BUGS parameter of system switches bug k on. BUGS = 0 (the default) is the
// system as specified. Only testbenches change it (system/uvm/README.md).
package system_pkg;

  localparam int BUG_TILE_SWAP = 0;   // row_tile[1] and row_tile[0] swapped on the way to the cluster
  localparam int BUG_SEL_LOW   = 1;   // load_sel[1] tied low on the way to the cluster
  localparam int BUG_DONE_BUSY = 2;   // the hostlink's done input taken from the cluster's busy
  localparam int N_BUGS        = 3;

endpackage
