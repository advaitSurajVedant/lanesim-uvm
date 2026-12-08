// hostlink_pkg: the command format of the hostlink, shared by its modules and its testbench.
// src/components/hostlink/README.md is the specification.
//
// One command = CMD_W = 93 bits:
//
//   [92:91] op      what the cluster does (see cmd_op_e)
//   [90:87] tile    TILE_W bits: the tile a WRITE, READ or LOAD names
//   [86:75] addr    ADDR_W bits. WRITE, READ: the low ROWF_W bits, addr[10:0], are a row field.
//                   LOAD: the top KIND_W bits, addr[11:10], are the load kind, the low LADDR_W
//                   bits, addr[9:0], the load address
//   [74:0]  data    DATA_W bits. WRITE: data[63:0] is the row. RUN: data[31:0] is N, the
//                   simulated cycles to run. LOAD: the word
//
// One result = 64 bits: the row of a READ, or {31'b0, error, cycles[31:0]} after a RUN.
package hostlink_pkg;

  // The two sizes of the machine this hostlink serves. The hostlink imports no other component's
  // package: src/rtl/system.sv stops the build if they differ from the tile's and the cluster's.
  localparam int TILE_W  = 4;                     // a tile number, on every port
  localparam int ROW_AW  = 10;                    // a row address: 1,024 rows per tile

  // Every other width follows from the two.
  localparam int ROWF_W  = ROW_AW + 1;            // 11: a row field, {nb, addr}
  localparam int KIND_W  = 2;                     // the load kind
  localparam int LADDR_W = ROW_AW;                // 10: a load address
  localparam int ADDR_W  = KIND_W + LADDR_W;      // 12: a kind and a load address, or a row field
  localparam int DATA_W  = 4 + 16 + 5 * ROWF_W;   // 75: one word of the compiled design, an instruction
  localparam int ROW_W   = 64;                    // one row
  localparam int RSP_W   = 64;
  localparam int CMD_W   = 2 + TILE_W + ADDR_W + DATA_W;   // 93

  // The return buffer: results of READ and RUN between the cluster and the result FIFO. A READ
  // holds its slot for 7 cluster clocks (1 issue register, 5 in the cluster, 1 in the buffer);
  // 8 is the next power of two.
  localparam int RB_DEPTH = 8;

  typedef enum logic [1:0] {
    CMD_WRITE = 2'd0,   // write data[63:0] to row addr[10:0] of tile
    CMD_RUN   = 2'd1,   // run N = data[31:0] simulated cycles; result {31'b0, error, cycles}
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
  localparam int BUG_BINARY   = 0;   // FIFO pointers cross clocks in binary, not Gray code
  localparam int BUG_FULL     = 1;   // full one word late: a DEPTH + 1st word overwrites the oldest
  localparam int BUG_EMPTY    = 2;   // empty one word early: the last word waits for the next one
  localparam int BUG_DONE     = 3;   // RUN: the result is taken without waiting for the last done
  localparam int BUG_DROP     = 4;   // the return buffer hands a result to a full result FIFO
  localparam int BUG_SLOT     = 5;   // a READ is issued without a reserved slot in the return buffer
  localparam int BUG_BARRIER  = 6;   // RUN: start while a READ is in flight
  localparam int BUG_EXTRA    = 7;   // a RUN of N >= 1 runs N + 1 cycles
  localparam int BUG_NO_STOP  = 8;   // a RUN does not stop when error is high after a cycle
  // hostlink_regs, the register front-end
  localparam int BUG_REGS_NO_WAIT   = 9;    // a CMD2 write ends at once; the push is lost if the FIFO is full
  localparam int BUG_REGS_RSP0_TAKE = 10;   // an RSP0 read also takes the result
  localparam int BUG_REGS_CMD1_LOW  = 11;   // a store to CMD1 lands in CMD0
  localparam int BUG_REGS_LATE_ACK  = 12;   // a CMD2 write ends a clock after its push: pushed twice
  localparam int N_BUGS             = 13;

endpackage
