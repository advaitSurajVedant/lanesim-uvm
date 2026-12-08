// hostlink_if: every port of the hostlink, as the UVM drivers, monitors and the cluster model see
// it. src/components/hostlink/README.md defines the host side; src/components/cluster/README.md defines the cluster side.
//
// The host side is driven on the falling edge of host_clk and sampled on the rising edge. The
// cluster model drives its outputs right after the rising edge of cluster_clk, as a register
// would. So values are always stable when the hostlink or a monitor samples them.
interface hostlink_if;
  import hostlink_pkg::*;

  // clocks and reset, made by tb_hostlink_top; a sequence may change the periods between phases
  logic             host_clk;
  logic             cluster_clk;
  logic             rst_n;
  real              host_ns    = 10.0;     // host clock period
  real              cluster_ns = 10.0;     // cluster clock period

  // host side
  logic             cmd_valid;
  logic             cmd_ready;
  cmd_t             cmd;
  logic             rsp_valid;
  logic             rsp_ready;
  logic [RSP_W-1:0] rsp;

  // cluster side
  logic             load_we;
  logic [KIND_W-1:0]  load_sel;
  logic [TILE_W-1:0]  load_tile;
  logic [LADDR_W-1:0] load_addr;
  logic [DATA_W-1:0]  load_wdata;
  logic             row_we;
  logic             row_re;
  logic [TILE_W-1:0] row_tile;
  logic [ROWF_W-1:0] row_addr;
  logic [63:0]      row_wdata;
  logic [63:0]      row_rdata;
  logic             row_rvalid;
  logic             start;
  logic             busy;
  logic             done;
  logic             error;
  logic [31:0]      cycles;

  // Testbench-only probes (not ports): words in each FIFO, from its two binary pointers; results
  // in the return buffer; a RUN or a LOAD in the executor's head register that waits for a READ
  // in flight or for the quiet window after a WRITE. Coverage reads them; no check does.
  int               cmdq_words;
  int               rspq_words;
  int               rb_words;
  logic             run_wait_read;
  logic             load_wait_read;
  logic             load_wait_write;
endinterface
