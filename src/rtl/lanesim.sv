// lanesim: the whole machine. The cpu runs the firmware (src/fw/), which takes the compiled
// design as a stream of words on img_* and passes it on, through hostlink_regs and the hostlink,
// to the cluster and its tiles (system). It reports on done, pass, fail, value and fault.
//
// src/rtl/README.md (lanesim) is the specification. This file only connects the blocks; each
// module's header, and the README of its component, says what it does.
//
//   block       module          clock          does
//   ----------  --------------  -------------  -----------------------------------------------
//   u_host_rst  hostlink_reset  host           rst_n, released in step with host_clk, for the
//                                              cpu and hostlink_regs
//   u_cpu       cpu             host           runs the firmware; external bus to u_regs, input
//                                              stream from img_*
//   u_regs      hostlink_regs   host           the cpu's bus to the hostlink's commands (cmd_t,
//                                              93 bits at AW = 10) and 64-bit results; SIZES at
//                                              0x1C
//   u_system    system          host, cluster  the hostlink, the cluster, the tiles; gets the raw
//                                              rst_n and releases it with its own copies
//
// Every address of the cpu's external bus (0x8000_0000 and up) goes to hostlink_regs, which
// decodes bus_addr[4:2]. Its parameter SIZES is this machine's sizes word, which the firmware
// reads (system_pkg::sizes_word: TILES, tile_pkg::AW, the log2 of PROG_DEPTH and of XCHG_DEPTH).
//
// hostlink_regs keeps BUG = 0 and the cpu its BUGS = 0: lanesim's own planted bugs (BUGS bits 5
// to 8, system_pkg) are in its wiring only, each on one of these wires; with BUGS = 0 each is a
// plain wire. BUGS goes down to system, which has bits 0 to 4.
//   cpu_bus_ready   bus_ready as the cpu gets it            BUG_READY_HIGH
//   regs_bus_addr   bus_addr as hostlink_regs gets it       BUG_ADDR4_LOW
//   cpu_in_valid    in_valid as the cpu gets it             BUG_IMG_VALID_HIGH
//   pass, fail      the cpu's pass and fail on the pins     BUG_PASS_FAIL
module lanesim
  import hostlink_pkg::cmd_t;
  import hostlink_pkg::RSP_W;
#(
  parameter int                            TILES      = 2,      // tiles in the cluster, 1 to 16, checked
  parameter int                            PROG_DEPTH = tile_pkg::DEFAULT_PROG_DEPTH,  // instructions per tile
  parameter int                            XCHG_DEPTH = cluster_pkg::DEFAULT_XCHG_DEPTH,  // entries in the exchange table
  parameter int                            DEPTH      = 16,     // words in each hostlink FIFO
  parameter int                            RAM_WORDS  = 4096,   // the cpu's RAM, 32-bit words
  parameter string                         RAM_INIT   = "",     // the firmware, a $readmemh file
  parameter logic [system_pkg::N_BUGS-1:0] BUGS       = '0      // planted bugs; 0 = none
) (
  input  logic        host_clk,
  input  logic        cluster_clk,
  input  logic        rst_n,          // one reset for everything, asynchronous

  // input stream (host_clk): the image, then the plan
  input  logic        img_valid,
  output logic        img_ready,
  input  logic [31:0] img_data,

  // the firmware's report (host_clk)
  output logic        done,
  output logic        pass,
  output logic        fail,
  output logic [31:0] value,
  output logic        fault
);

  // Build-time check: a tile number has cluster_pkg::TW bits, so more tiles would alias.
  if (TILES < 1 || TILES > cluster_pkg::MAX_TILES) begin : g_bad_tiles
    $fatal(1, "lanesim: TILES = %0d; it must be 1 to %0d (2**TW, TW = %0d tile number bits)",
           TILES, cluster_pkg::MAX_TILES, cluster_pkg::TW);
  end

  // Build-time check: SIZES holds the log2 of each depth, so each must be a power of two.
  if ((PROG_DEPTH & (PROG_DEPTH - 1)) != 0) begin : g_bad_prog_depth
    $fatal(1, "lanesim: PROG_DEPTH = %0d; SIZES holds its log2, so it must be a power of two",
           PROG_DEPTH);
  end
  if ((XCHG_DEPTH & (XCHG_DEPTH - 1)) != 0) begin : g_bad_xchg_depth
    $fatal(1, "lanesim: XCHG_DEPTH = %0d; SIZES holds its log2, so it must be a power of two",
           XCHG_DEPTH);
  end

  // The sizes of this machine, read by the firmware at 0x1C.
  localparam logic [31:0] SIZES = system_pkg::sizes_word(TILES, tile_pkg::AW, PROG_DEPTH,
                                                         XCHG_DEPTH);

  // hostlink_reset for the cpu and hostlink_regs
  logic             host_rst_n;

  // cpu to hostlink_regs: the external bus
  logic             bus_valid;
  logic             bus_ready;
  logic [31:0]      bus_addr;
  logic [31:0]      bus_wdata;
  logic [3:0]       bus_wstrb;
  logic [31:0]      bus_rdata;

  // hostlink_regs to system: the hostlink's host side
  logic             cmd_valid;
  logic             cmd_ready;
  cmd_t             cmd;
  logic             rsp_valid;
  logic             rsp_ready;
  logic [RSP_W-1:0] rsp;

  // the cpu's status pins before the pins
  logic             cpu_pass;
  logic             cpu_fail;

  // the wires a planted bug can change
  logic             cpu_bus_ready;
  logic [31:0]      regs_bus_addr;
  logic             cpu_in_valid;

  assign cpu_bus_ready = BUGS[system_pkg::BUG_READY_HIGH] ? 1'b1 : bus_ready;
  assign regs_bus_addr = BUGS[system_pkg::BUG_ADDR4_LOW] ? {bus_addr[31:5], 1'b0, bus_addr[3:0]}
                                                          : bus_addr;
  assign cpu_in_valid  = BUGS[system_pkg::BUG_IMG_VALID_HIGH] ? 1'b1 : img_valid;
  assign pass          = BUGS[system_pkg::BUG_PASS_FAIL] ? cpu_fail : cpu_pass;
  assign fail          = BUGS[system_pkg::BUG_PASS_FAIL] ? cpu_pass : cpu_fail;

  hostlink_reset u_host_rst (.clk(host_clk), .rst_n, .rst_n_sync(host_rst_n));

  cpu #(.RAM_WORDS(RAM_WORDS), .RAM_INIT(RAM_INIT)) u_cpu (
    .clk(host_clk), .rst_n(host_rst_n),
    .in_valid(cpu_in_valid), .in_ready(img_ready), .in_data(img_data),
    .bus_valid, .bus_ready(cpu_bus_ready), .bus_addr, .bus_wdata, .bus_wstrb, .bus_rdata,
    .done, .pass(cpu_pass), .fail(cpu_fail), .value, .fault
  );

  hostlink_regs #(.SIZES(SIZES)) u_regs (
    .host_clk, .rst_n(host_rst_n),
    .bus_valid, .bus_ready, .bus_addr(regs_bus_addr), .bus_wdata, .bus_wstrb, .bus_rdata,
    .cmd_valid, .cmd_ready, .cmd, .rsp_valid, .rsp_ready, .rsp
  );

  system #(.TILES(TILES), .PROG_DEPTH(PROG_DEPTH), .XCHG_DEPTH(XCHG_DEPTH), .DEPTH(DEPTH),
           .BUGS(BUGS)) u_system (
    .host_clk, .cluster_clk, .rst_n,
    .cmd_valid, .cmd_ready, .cmd, .rsp_valid, .rsp_ready, .rsp
  );

endmodule
