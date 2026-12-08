// cluster_if: the cluster's ports, as the UVM drivers and monitors see them.
//
// Everything is driven on the falling edge of clk and sampled on the rising edge, so values are
// always stable when the cluster or a monitor looks at them. A row read is answered with
// row_rvalid HOST_RD_LAT clocks after row_re (cluster_pkg). src/components/cluster/README.md defines the ports.
interface cluster_if (input logic clk);
  import tile_pkg::*;
  import cluster_pkg::*;

  localparam int LANES = DEFAULT_LANES;

  logic             rst_n;
  // load port
  logic             load_we;
  load_sel_e        load_sel;
  tile_t            load_tile;
  logic [LAW-1:0]   load_addr;
  logic [LW-1:0]    load_wdata;
  // row port
  logic             row_we;
  logic             row_re;
  tile_t            row_tile;
  row_t             row_addr;
  logic [LANES-1:0] row_wdata;
  logic [LANES-1:0] row_rdata;
  logic             row_rvalid;
  // run control and status
  logic             start;
  logic             busy;
  logic             done;
  logic             error;
  logic [31:0]      cycles;

  // Testbench-only markers (not cluster ports), so a design-level monitor can stay passive:
  logic             out_re;      // this clock asks for output bit out_idx (answered HOST_RD_LAT clocks later)
  logic [15:0]      out_idx;
  logic             cycle_end;   // all outputs of this simulated cycle have been read
endinterface
