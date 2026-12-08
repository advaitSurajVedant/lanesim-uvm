// The boundary between the hostlink and the cluster in one cluster clock, as the cluster's ports
// see it, or a reset that came (rst_edge).
class system_boundary_obs extends uvm_object;
  `uvm_object_utils(system_boundary_obs)
  longint unsigned clk_n;          // cluster clocks since time 0
  bit              rst_edge;       // rst_n fell; busy and reads tell what was in progress
  int unsigned     reads;          // row_re not yet answered (counted by the monitor)
  logic            rst_n;
  logic            load_we;
  logic [1:0]      load_sel;
  logic [TW-1:0]   load_tile;
  logic [LAW-1:0]  load_addr;
  logic [LW-1:0]   load_wdata;
  logic            row_we;
  logic            row_re;
  logic [TW-1:0]   row_tile;
  logic [RW-1:0]   row_addr;
  logic [63:0]     row_wdata;
  logic [63:0]     row_rdata;
  logic            row_rvalid;
  logic            start;
  logic            busy;
  logic            done;
  logic            error;
  logic [31:0]     cycles;

  function new(string name = "system_boundary_obs");
    super.new(name);
  endfunction

  // Every bit of the boundary in one vector, in the order of bit_name().
  localparam int N_BITS = 1 + 2 + TW + LAW + LW + 1 + 1 + TW + RW + 64 + 64 + 1 + 1 + 1 + 1 + 1 + 32;

  function logic [N_BITS-1:0] bits();
    return {cycles, error, done, busy, start, row_rvalid, row_rdata, row_wdata, row_addr, row_tile,
            row_re, row_we, load_wdata, load_addr, load_tile, load_sel, load_we};
  endfunction

  // The name of bit k of bits(), e.g. "load_wdata[12]".
  static function string bit_name(int k);
    string names [17] = '{"load_we", "load_sel", "load_tile", "load_addr", "load_wdata", "row_we",
                          "row_re", "row_tile", "row_addr", "row_wdata", "row_rdata", "row_rvalid",
                          "start", "busy", "done", "error", "cycles"};
    int    widths[17] = '{1, 2, TW, LAW, LW, 1, 1, TW, RW, 64, 64, 1, 1, 1, 1, 1, 32};
    foreach (widths[i]) begin
      if (k < widths[i]) return widths[i] == 1 ? names[i] : $sformatf("%s[%0d]", names[i], k);
      k -= widths[i];
    end
    return "?";
  endfunction
endclass
