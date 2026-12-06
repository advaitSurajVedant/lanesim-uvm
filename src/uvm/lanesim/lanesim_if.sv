// lanesim_if: the pins of lanesim other than the input stream, as the pin monitor and the
// sequences see them. src/rtl/README.md (lanesim) defines them. The input stream img_* is the
// cpu's input stream under another name; it is in cpu_if, for the cpu's stream agent.
//
// The sequences change rst_n on a falling edge of host_clk; the pin monitor samples on the
// rising edge.
interface lanesim_if;
  // clocks and reset, made by tb_lanesim_top and the sequences
  logic        host_clk;
  logic        cluster_clk;
  logic        rst_n;
  real         host_ns    = 10.0;      // host clock period
  real         cluster_ns = 7.3;       // cluster clock period

  // the firmware's report
  logic        done;
  logic        pass;
  logic        fail;
  logic [31:0] value;
  logic        fault;
endinterface
