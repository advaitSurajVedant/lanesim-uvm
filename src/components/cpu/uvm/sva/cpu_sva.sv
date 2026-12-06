// cpu_sva: assertions bound into the cpu (src/components/cpu/README.md, Transfers, Reset, Faults).
//
//   a_bus_hold         a waiting external transfer keeps bus_valid, address, data and byte
//                      enables until bus_ready
//   a_bus_ext_only     bus_valid only for an address of the external bus
//   a_bus_every_ext    every request of the core for an external address is on the bus
//   a_one_region       at most one region acts in a clock: RAM write, status write, value
//                      write, bus transfer, unmapped access
//   a_internal_now     a request for an internal address is answered in the same clock, but
//                      a read of IN_DATA, which waits for in_valid
//   a_fault_cause      fault rises only in the clock after an unmapped access or a trap
//   a_fault_sticky     fault does not fall while rst_n is high
//   a_status_cause     done, pass, fail change only in the clock after a status write
//   a_value_cause      value changes only in the clock after a value write
//   a_reset_quiet      while rst_n is low: no bus_valid, no write, every pin low
//   a_in_ready_read    in_ready is high exactly while the core asks for a read of IN_DATA
//   a_in_one_take      a take (in_valid and in_ready) happens exactly when a read of IN_DATA
//                      ends: one take per read
//   a_in_reset         while rst_n is low: in_ready low, so nothing is taken
`ifdef LANESIM_UVM
  `define CPU_SVA_ERR(msg) `uvm_error("CPU_SVA", msg)
`else
  `define CPU_SVA_ERR(msg) $error("CPU_SVA: %s", msg);
`endif

module cpu_sva
`ifdef LANESIM_UVM
  import uvm_pkg::*;
`endif
(
  input logic        clk,
  input logic        rst_n,
  input logic        bus_valid,
  input logic        bus_ready,
  input logic [31:0] bus_addr,
  input logic [31:0] bus_wdata,
  input logic [3:0]  bus_wstrb,
  input logic        done,
  input logic        pass,
  input logic        fail,
  input logic [31:0] value,
  input logic        fault,
  input logic        in_valid,
  input logic        in_ready,
  input logic        core_valid,
  input logic [31:0] core_addr,
  input logic [3:0]  core_wstrb,
  input logic        core_trap,
  input logic        map_ready,
  input logic [3:0]  map_ram_wstrb,
  input logic        map_status_we,
  input logic [3:0]  map_value_we,
  input logic        map_unmapped
);
`ifdef LANESIM_UVM
  `include "uvm_macros.svh"
`endif

  // a read of IN_DATA (0x4000_0008, src/components/cpu/README.md, Memory map)
  logic in_read;
  assign in_read = core_valid && core_addr == 32'h4000_0008 && core_wstrb == 4'b0000;

  a_bus_hold: assert property (@(posedge clk) disable iff (!rst_n)
                               bus_valid && !bus_ready |=> bus_valid && bus_addr == $past(bus_addr) &&
                               bus_wdata == $past(bus_wdata) && bus_wstrb == $past(bus_wstrb))
    else `CPU_SVA_ERR($sformatf("the transfer to %h changed or ended before bus_ready", $past(bus_addr)))

  a_bus_ext_only: assert property (@(posedge clk) disable iff (!rst_n) bus_valid |-> bus_addr[31])
    else `CPU_SVA_ERR($sformatf("bus_valid for the internal address %h", bus_addr))

  a_bus_every_ext: assert property (@(posedge clk) disable iff (!rst_n)
                                    core_valid && core_addr[31] |-> bus_valid)
    else `CPU_SVA_ERR($sformatf("the core's request for %h is not on the bus", core_addr))

  a_one_region: assert property (@(posedge clk) disable iff (!rst_n)
                                 $onehot0({|map_ram_wstrb, map_status_we, |map_value_we, bus_valid, map_unmapped}))
    else `CPU_SVA_ERR($sformatf("more than one region acts for the address %h", core_addr))

  a_internal_now: assert property (@(posedge clk) disable iff (!rst_n)
                                   core_valid && !core_addr[31] && !in_read |-> map_ready)
    else `CPU_SVA_ERR($sformatf("the request for the internal address %h was not answered at once", core_addr))

  a_fault_cause: assert property (@(posedge clk) disable iff (!rst_n)
                                  $past(rst_n) && fault && !$past(fault) |-> $past(map_unmapped || core_trap))
    else `CPU_SVA_ERR("fault rose with no unmapped access and no trap")

  a_fault_sticky: assert property (@(posedge clk) disable iff (!rst_n) $past(fault) |-> fault)
    else `CPU_SVA_ERR("fault fell while rst_n was high")

  a_status_cause: assert property (@(posedge clk) disable iff (!rst_n)
                                   $past(rst_n) && {done, pass, fail} != $past({done, pass, fail})
                                   |-> $past(map_status_we))
    else `CPU_SVA_ERR("done, pass or fail changed with no status write")

  a_value_cause: assert property (@(posedge clk) disable iff (!rst_n)
                                  $past(rst_n) && value != $past(value) |-> $past(|map_value_we))
    else `CPU_SVA_ERR("value changed with no value write")

  a_reset_quiet: assert property (@(posedge clk)
                                  !rst_n |-> !bus_valid && map_ram_wstrb == '0 && !map_status_we &&
                                  map_value_we == '0 && !done && !pass && !fail && value == '0 && !fault)
    else `CPU_SVA_ERR("something is driven or written while rst_n is low")

  a_in_ready_read: assert property (@(posedge clk) disable iff (!rst_n) in_ready == in_read)
    else `CPU_SVA_ERR($sformatf("in_ready %0d with a request %0d for %h, strobes %b", in_ready,
                                core_valid, core_addr, core_wstrb))

  a_in_one_take: assert property (@(posedge clk) disable iff (!rst_n)
                                  (in_valid && in_ready) == (in_read && map_ready))
    else `CPU_SVA_ERR($sformatf("take %0d, but a read of IN_DATA ending %0d", in_valid && in_ready,
                                in_read && map_ready))

  a_in_reset: assert property (@(posedge clk) !rst_n |-> !in_ready)
    else `CPU_SVA_ERR("in_ready high while rst_n is low")
endmodule

bind cpu cpu_sva u_sva (
  .clk, .rst_n, .bus_valid, .bus_ready, .bus_addr, .bus_wdata, .bus_wstrb,
  .done, .pass, .fail, .value, .fault, .in_valid, .in_ready,
  .core_valid, .core_addr, .core_wstrb, .core_trap, .map_ready, .map_ram_wstrb, .map_status_we, .map_value_we,
  .map_unmapped
);
