// hostlink_pkg: the command format of the hostlink, shared by its modules and its testbench.
// hostlink/README.md is the specification.
//
// One command = 93 bits:
//
//   [92:91] op      what the cluster does (see cmd_op_e)
//   [90:87] tile    the tile a WRITE, READ or LOAD names
//   [86:75] addr    WRITE, READ: addr[10:0] is a row field. LOAD: addr[11:10] is the load kind,
//                   addr[9:0] the load address
//   [74:0]  data    WRITE: data[63:0] is the row. LOAD: the word
//
// One result = 64 bits: the row of a READ, or {31'b0, error, cycles[31:0]} after a RUN.
package hostlink_pkg;

  localparam int TILE_W = 4;     // a tile number, on every port
  localparam int ADDR_W = 12;
  localparam int DATA_W = 75;    // one word of the compiled design
  localparam int ROW_W  = 64;    // one row
  localparam int RSP_W  = 64;
  localparam int CMD_W  = 2 + TILE_W + ADDR_W + DATA_W;   // 93

  typedef enum logic [1:0] {
    CMD_WRITE = 2'd0,   // write data[63:0] to row addr[10:0] of tile
    CMD_RUN   = 2'd1,   // run one simulated cycle; result {31'b0, error, cycles}
    CMD_READ  = 2'd2,   // read row addr[10:0] of tile; result the row
    CMD_LOAD  = 2'd3    // load word data, kind addr[11:10], address addr[9:0], for tile
  } cmd_op_e;

  typedef struct packed {
    cmd_op_e             op;
    logic [TILE_W-1:0]   tile;
    logic [ADDR_W-1:0]   addr;
    logic [DATA_W-1:0]   data;
  } cmd_t;

  // Planted bugs, for checking that the tests catch them: bit k of the BUG parameter of hostlink
  // switches bug k on. BUG = 0 (the default) is the hostlink as specified.
  localparam int BUG_BINARY = 0;   // FIFO pointers cross clocks in binary, not Gray code
  localparam int BUG_FULL   = 1;   // full one word late: a DEPTH + 1st word overwrites the oldest
  localparam int BUG_EMPTY  = 2;   // empty one word early: the last word waits for the next one
  localparam int BUG_DONE   = 3;   // RUN: the result is taken without waiting for done
  localparam int BUG_DROP   = 4;   // a result that finds the result FIFO full is dropped
  localparam int N_BUGS     = 5;

endpackage
