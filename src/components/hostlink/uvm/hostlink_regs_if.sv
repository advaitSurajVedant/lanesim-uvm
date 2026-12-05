// hostlink_regs_if: the bus side of hostlink_regs, as the bus agent sees it. src/components/hostlink/README.md
// (Register front-end) defines it. The host side of hostlink_regs is the host side of hostlink,
// in hostlink_if.
//
// The bus agent drives on the falling edge of host_clk; hostlink_regs and the monitor sample on
// the rising edge.
interface hostlink_regs_if;
  logic        host_clk;       // the same clock as hostlink_if.host_clk
  logic        rst_n;          // hostlink_regs' reset: hostlink_if.rst_n released in step with host_clk

  logic        bus_valid;
  logic        bus_ready;
  logic [31:0] bus_addr;
  logic [31:0] bus_wdata;
  logic [3:0]  bus_wstrb;
  logic [31:0] bus_rdata;
endinterface
