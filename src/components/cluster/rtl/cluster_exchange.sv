// cluster_exchange: the exchange table, the copy pipeline, and the row port of every tile.
//
// The row port of each tile is driven by the host while the cluster is idle and by the exchange
// while it runs. One exchange entry copies one row (src/components/cluster/README.md):
//
//   XR        read slot: the holding register (xr_entry) names src_tile and src_row; that
//             tile's row_re goes high. The table output already holds the next entry, and the
//             table reads the one after it
//   X1 .. XL  the tile's row port and state memory, L = ROW_RD_LAT (tile_pkg); in XL the row
//             arrives from the tile and is registered (w_data)
//   XW        write slot: dst_row of dst_tile is written from w_data
//
// So a row is written XCHG_LAG = ROW_RD_LAT + 1 clocks after it is read. A tile's row port takes
// one access per clock, so the read slot waits (a stall) when its entry reads the tile that XW
// writes in the same clock. An entry that names a tile at or above TILES is skipped: it uses its
// read slot, reads and writes nothing, and raises xchg_skip.
//
// The table's block RAM output goes only into the holding register, through one mux (load or
// hold). The stall, the read slot, the tile select and the next table address are decided from
// registers: the holding register, the count of entries left, the write slot.
//
// After the last entry an end marker takes one read slot and follows the entries through the
// copy pipeline; when it reaches XW every write is done and xchg_fin goes high.
//
// The host's row reads pass one more register than the tile's (row_rdata, row_rvalid), so the
// host sees its row HOST_RD_LAT = ROW_RD_LAT + 1 clocks after row_re. A read of a tile at or
// above TILES is answered as well, with 0.
//
// Datapath registers (the table output, row values, row fields, tile numbers) have no reset:
// they only matter under a valid bit that has one.
module cluster_exchange
  import tile_pkg::*;
  import cluster_pkg::*;
#(
  parameter int                TILES      = 2,
  parameter int                XCHG_DEPTH = DEFAULT_XCHG_DEPTH,
  parameter int                LANES      = DEFAULT_LANES,
  parameter logic [N_BUGS-1:0] BUGS       = '0
) (
  input  logic              clk,
  input  logic              rst_n,

  // load port: table entries and the table length (decoded by cluster_ctrl)
  input  logic              ctrl_xchg_we,
  input  logic              ctrl_len_we,
  input  logic [LAW-1:0]    load_addr,
  input  xchg_entry_t       load_entry,      // the entry of a LOAD_XCHG word (xchg_entry)
  input  logic [XLW-1:0]    load_len,        // load_wdata[XLW-1:0]: 10:0 at AW = 10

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
  localparam int TL  = ROW_RD_LAT;               // the tile's row read latency

  // A tile number below TILES (a 5-bit compare, so that TILES = 16 works).
  function automatic logic tile_ok(tile_t t);
    return {1'b0, t} < (TW + 1)'(TILES);
  endfunction

  // The row a tile answers with; 0 for a tile number at or above TILES.
  function automatic logic [LANES-1:0] row_of(tile_t t, logic [LANES-1:0] rdata [TILES]);
    row_of = '0;
    for (int k = 0; k < TILES; k++)
      if (t == TW'(k)) row_of = rdata[k];
  endfunction

  // ---- The table and the holding register ----------------------------------------------------
  logic [XLW-1:0] len, len_run;
  logic [XLW-1:0] rem;                       // entries left, the one in the read slot included
  logic           xr_more, xr_last;          // rem != 0, rem == 1
  logic [XLW-1:0] fa;                        // the next entry to read from the table
  xchg_entry_t    tb_entry;                  // the table output: entry fa - 1
  xchg_entry_t    xr_entry;                  // the holding register: the entry in the read slot
  logic           tb_re, xr_load;
  logic [1:0]     prime;                     // clocks of busy so far, up to 2 (thermometer)
  logic           xr_ok, xr_slot, end_slot, end_sent;

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)           len <= '0;
    else if (ctrl_len_we) len <= load_len;
  end

  // The planted bug BUG_SKIP_LAST stops one entry early.
  assign len_run = (BUGS[BUG_SKIP_LAST] && len != '0) ? len - XLW'(1) : len;

  tile_sdp_ram #(.WIDTH(XW), .DEPTH(XCHG_DEPTH), .OUT_REG(1'b0)) u_table (
    .clk  (clk),
    .we   (ctrl_xchg_we),
    .waddr(XAW'(load_addr)),
    .wdata(load_entry),
    .re   (tb_re),
    .raddr(XAW'(fa)),
    .rdata(tb_entry)
  );

  // In the first two clocks of busy (the tiles run then, and the table cannot be loaded) the
  // table is read twice: entry 0 goes into the holding register, entry 1 stays at the table
  // output. Both hold until the first read slot.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)     prime <= '0;
    else if (!busy) prime <= '0;
    else            prime <= {prime[0], 1'b1};
  end

  // The holding register takes the table output when its read slot is used, and holds on a
  // stall. The planted bug BUG_NO_HOLD loads it on a stall as well.
  assign tb_re   = (busy && !prime[1]) || xr_slot;
  assign xr_load = (busy && prime == 2'b01) ||
                   (BUGS[BUG_NO_HOLD] ? ctrl_xchg_run && xr_more : xr_slot);

  always_ff @(posedge clk) begin
    if (xr_load) xr_entry <= tb_entry;
  end

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)        fa <= '0;
    else if (!busy)    fa <= '0;
    else if (tb_re)    fa <= fa + XLW'(1);
  end

  // ---- XR: the read slot ---------------------------------------------------------------------
  // Every decision here is made from registers: the holding register, the count of entries
  // left (with its two flags), the copy pipeline's write slot.
  logic             w_valid, w_end;
  tile_t            w_tile;
  row_t             w_row;
  logic [LANES-1:0] w_data;
  logic             w_hit;                   // the write in this clock is for the slot's tile

  // Written so the stall decision (w_hit) is one gate from each use.
  assign w_hit      = w_valid && w_tile == xr_entry.src_tile && !BUGS[BUG_NO_STALL];
  assign xr_ok      = tile_ok(xr_entry.src_tile) && tile_ok(xr_entry.dst_tile);
  assign xchg_stall = ctrl_xchg_run && xr_more && xr_ok && w_hit;
  assign xr_slot    = ctrl_xchg_run && xr_more && !(xr_ok && w_hit);
  assign xchg_rd    = ctrl_xchg_run && xr_more && xr_ok && !w_hit;
  assign xchg_skip  = ctrl_xchg_run && xr_more && !xr_ok;
  assign end_slot   = ctrl_xchg_run && !xr_more && !end_sent;

  // While the exchange is off, the count is set from the length; each used read slot takes one.
  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      rem      <= '0;
      xr_more  <= 1'b0;
      xr_last  <= 1'b0;
      end_sent <= 1'b0;
    end else if (!ctrl_xchg_run) begin
      rem      <= len_run;
      xr_more  <= len_run != '0;
      xr_last  <= len_run == XLW'(1);
      end_sent <= 1'b0;
    end else begin
      if (xr_slot) begin
        rem     <= rem - XLW'(1);
        xr_more <= !xr_last;
        xr_last <= rem == XLW'(2);
      end
      if (end_slot) end_sent <= 1'b1;
    end
  end

  // ---- X1 .. X<TL>, XW: the copy pipeline ----------------------------------------------------
  // x_*[i] is the entry read i + 1 clocks ago. The tile answers in the last of them; the row is
  // registered (w_data) and written in XW.
  logic  x_valid [TL];
  logic  x_end   [TL];
  tile_t x_src   [TL];
  tile_t x_dst   [TL];
  row_t  x_row   [TL];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      x_valid <= '{default: 1'b0};
      x_end   <= '{default: 1'b0};
      w_valid <= 1'b0;
      w_end   <= 1'b0;
    end else begin
      x_valid[0] <= xchg_rd;
      x_end[0]   <= end_slot;
      for (int i = 1; i < TL; i++) begin
        x_valid[i] <= x_valid[i - 1];
        x_end[i]   <= x_end[i - 1];
      end
      w_valid <= x_valid[TL - 1];
      w_end   <= x_end[TL - 1];
    end
  end

  always_ff @(posedge clk) begin
    x_src[0] <= xr_entry.src_tile;
    x_dst[0] <= xr_entry.dst_tile;
    x_row[0] <= xr_entry.dst_row;
    for (int i = 1; i < TL; i++) begin
      x_src[i] <= x_src[i - 1];
      x_dst[i] <= x_dst[i - 1];
      x_row[i] <= x_row[i - 1];
    end
    w_tile <= x_dst[TL - 1];
    w_row  <= x_row[TL - 1];
    w_data <= row_of(x_src[TL - 1], tile_row_rdata);
  end

  assign xchg_fin = w_end;

  // ---- The row port of every tile ------------------------------------------------------------
  for (genvar k = 0; k < TILES; k++) begin : g_port
    logic host_k, xr_k, xw_k;
    assign host_k = !busy && row_tile == TW'(k);
    assign xr_k   = ctrl_xchg_run && xr_more && xr_ok && xr_entry.src_tile == TW'(k) && !w_hit;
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

  // ---- Host reads: the tile answers after TL clocks, the register here adds 1 ----------------
  // A read of a tile at or above TILES is answered as well, with 0.
  logic  h_re_q   [TL];
  tile_t h_tile_q [TL];

  always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
      h_re_q     <= '{default: 1'b0};
      row_rvalid <= 1'b0;
    end else begin
      h_re_q[0] <= row_re && !busy;
      for (int i = 1; i < TL; i++) h_re_q[i] <= h_re_q[i - 1];
      row_rvalid <= h_re_q[TL - 1];
    end
  end

  always_ff @(posedge clk) begin
    h_tile_q[0] <= row_tile;
    for (int i = 1; i < TL; i++) h_tile_q[i] <= h_tile_q[i - 1];
    row_rdata <= row_of(h_tile_q[TL - 1], tile_row_rdata);
  end

endmodule
