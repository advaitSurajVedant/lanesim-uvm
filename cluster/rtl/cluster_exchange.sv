// cluster_exchange: the exchange table, the copy pipeline, and the row port of every tile.
//
// The row port of each tile is driven by the host while the cluster is idle and by the exchange
// while it runs. One exchange entry copies one row (cluster/README.md):
//
//   XR    read slot: the entry at the table output names src_tile and src_row; that tile's
//         row_re goes high. The next entry is fetched from the table in the same clock
//   X1    the tile's state memory is read
//   X2    the row arrives from the tile and is registered (w_data)
//   XW    write slot: dst_row of dst_tile is written from w_data
//
// So a row is written 3 clocks after it is read (XCHG_LAG). A tile's row port takes one access
// per clock, so the read slot waits (a stall) when its entry reads the tile that XW writes in
// the same clock. An entry that names a tile at or above TILES is skipped: it uses its read slot,
// reads and writes nothing, and raises xchg_skip.
//
// After the last entry an end marker takes one read slot and follows the entries through X1, X2
// and XW; when it reaches XW every write is done and xchg_fin goes high.
//
// The host's row reads pass one more register than the tile's (row_rdata, row_rvalid), so the
// host sees its row 3 clocks after row_re.
//
// Datapath registers (the table output, row values, row fields, tile numbers) have no reset:
// they only matter under a valid bit that has one.
module cluster_exchange
  import tile_pkg::*;
  import cluster_pkg::*;
#(
  parameter int                TILES      = 2,
  parameter int                XCHG_DEPTH = 1024,
  parameter int                LANES      = DEFAULT_LANES,
  parameter logic [N_BUGS-1:0] BUGS       = '0
) (
  input  logic              clk,
  input  logic              rst_n,

  // load port: table entries and the table length (decoded by cluster_ctrl)
  input  logic              ctrl_xchg_we,
  input  logic              ctrl_len_we,
  input  logic [AW-1:0]     load_addr,
  input  xchg_entry_t       load_entry,      // load_wdata[29:0]
  input  logic [10:0]       load_len,        // load_wdata[10:0]

  // run control
  input  logic              busy,
  input  logic              ctrl_xchg_run,
  output logic              xchg_fin,
  output logic              xchg_skip,
  output logic              xchg_stall,      // the read slot waits this clock (for assertions)
  output logic              xchg_rd,         // the read slot reads a row this clock

  // host row port
  input  logic              row_we,
  input  logic              row_re,
  input  tile_t             row_tile,
  input  row_t              row_addr,
  input  logic [LANES-1:0]  row_wdata,
  output logic [LANES-1:0]  row_rdata,
  output logic              row_rvalid,

  // the row port of every tile
  output logic              xc_row_we    [TILES],
  output logic              xc_row_re    [TILES],
  output row_t              xc_row_addr  [TILES],
  output logic [LANES-1:0]  xc_row_wdata,
  input  logic [LANES-1:0]  tile_row_rdata [TILES]
);

  localparam int XAW = $clog2(XCHG_DEPTH);

  // The row a tile answers with; 0 for a tile number at or above TILES.
  function automatic logic [LANES-1:0] row_of(tile_t t, logic [LANES-1:0] rdata [TILES]);
    row_of = '0;
    for (int k = 0; k < TILES; k++)
      if (t == TW'(k)) row_of = rdata[k];
  endfunction

  // ---- The table -----------------------------------------------------------------------------
  logic [10:0]    len, len_run;
  logic [10:0]    idx;                       // the entry at the table output (xr_entry)
  logic [XAW-1:0] raddr;
  xchg_entry_t    xr_entry;
  logic           xr_more, xr_ok, xr_slot, end_slot, end_sent;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)           len <= '0;
    else if (ctrl_len_we) len <= load_len;
  end

  // The planted bug BUG_SKIP_LAST stops one entry early.
  assign len_run = (BUGS[BUG_SKIP_LAST] && len != '0) ? len - 11'd1 : len;

  tile_sdp_ram #(.WIDTH(XW), .DEPTH(XCHG_DEPTH), .OUT_REG(1'b0)) u_table (
    .clk  (clk),
    .we   (ctrl_xchg_we),
    .waddr(XAW'(load_addr)),
    .wdata(load_entry),
    .re   (1'b1),
    .raddr(raddr),
    .rdata(xr_entry)
  );

  // ---- XR: the read slot ---------------------------------------------------------------------
  logic             w_valid, w_end;
  tile_t            w_tile;
  row_t             w_row;
  logic [LANES-1:0] w_data;

  assign xr_more    = ctrl_xchg_run && idx < len_run;
  assign xr_ok      = int'(xr_entry.src_tile) < TILES && int'(xr_entry.dst_tile) < TILES;
  assign xchg_stall = xr_more && xr_ok && w_valid && w_tile == xr_entry.src_tile &&
                      !BUGS[BUG_NO_STALL];
  assign xr_slot    = xr_more && !xchg_stall;
  assign xchg_rd    = xr_slot && xr_ok;
  assign xchg_skip  = xr_slot && !xr_ok;
  assign end_slot   = ctrl_xchg_run && !xr_more && !end_sent;

  // While the exchange is off, the table output shows entry 0, ready for the first read slot.
  assign raddr = XAW'(xr_slot ? idx + 11'd1 : idx);

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      idx      <= '0;
      end_sent <= 1'b0;
    end else if (!ctrl_xchg_run) begin
      idx      <= '0;
      end_sent <= 1'b0;
    end else begin
      if (xr_slot)  idx      <= idx + 11'd1;
      if (end_slot) end_sent <= 1'b1;
    end
  end

  // ---- X1, X2, XW: the copy pipeline ---------------------------------------------------------
  logic  x1_valid, x1_end, x2_valid, x2_end;
  tile_t x1_src, x1_dst, x2_src, x2_dst;
  row_t  x1_row, x2_row;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      x1_valid <= 1'b0; x1_end <= 1'b0;
      x2_valid <= 1'b0; x2_end <= 1'b0;
      w_valid  <= 1'b0; w_end  <= 1'b0;
    end else begin
      x1_valid <= xchg_rd;  x1_end <= end_slot;
      x2_valid <= x1_valid; x2_end <= x1_end;
      w_valid  <= x2_valid; w_end  <= x2_end;
    end
  end

  always_ff @(posedge clk) begin
    x1_src <= xr_entry.src_tile;
    x1_dst <= xr_entry.dst_tile;
    x1_row <= xr_entry.dst_row;
    x2_src <= x1_src;
    x2_dst <= x1_dst;
    x2_row <= x1_row;
    w_tile <= x2_dst;
    w_row  <= x2_row;
    w_data <= row_of(x2_src, tile_row_rdata);
  end

  assign xchg_fin = w_end;

  // ---- The row port of every tile ------------------------------------------------------------
  logic host_rd;
  assign host_rd = row_re && !busy && int'(row_tile) < TILES;

  for (genvar k = 0; k < TILES; k++) begin : g_port
    logic host_k, xr_k, xw_k;
    assign host_k = !busy && row_tile == TW'(k);
    assign xr_k   = xchg_rd && xr_entry.src_tile == TW'(k);
    assign xw_k   = w_valid && w_tile == TW'(k);
    always_comb begin
      if (busy) begin
        xc_row_re[k]   = xr_k;
        xc_row_we[k]   = xw_k;
        xc_row_addr[k] = xw_k ? w_row : xr_entry.src_row;
      end else begin
        xc_row_re[k]   = row_re && host_k;
        xc_row_we[k]   = row_we && host_k;
        xc_row_addr[k] = row_addr;
      end
    end
  end
  assign xc_row_wdata = busy ? w_data : row_wdata;

  // ---- Host reads: the tile answers after 2 clocks, the register here adds 1 -----------------
  logic [1:0] h_re_q;
  tile_t      h_tile_q [2];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      h_re_q     <= '0;
      row_rvalid <= 1'b0;
    end else begin
      h_re_q     <= {h_re_q[0], host_rd};
      row_rvalid <= h_re_q[1];
    end
  end

  always_ff @(posedge clk) begin
    h_tile_q  <= '{row_tile, h_tile_q[0]};
    row_rdata <= row_of(h_tile_q[1], tile_row_rdata);
  end

endmodule
