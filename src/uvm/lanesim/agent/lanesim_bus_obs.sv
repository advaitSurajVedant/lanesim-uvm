// One transfer on the cpu's external bus, as lanesim_bus_monitor saw it end: its address, the
// register of hostlink_regs the address names (bus_addr[4:2], src/components/hostlink/README.md,
// Registers), a load or a store, and the data.
class lanesim_bus_obs extends uvm_object;
  `uvm_object_utils(lanesim_bus_obs)
  logic [31:0] addr;
  regs_e       regn;                     // the register, from addr[4:2]
  bit          store;                    // bus_wstrb not 0000: a store
  logic [3:0]  wstrb;
  logic [31:0] wdata;
  logic [31:0] rdata;                    // a load: the data the cpu takes

  function new(string name = "lanesim_bus_obs");
    super.new(name);
  endfunction

  function string convert2string();
    return store ? $sformatf("store %s (%h) wstrb %b data %h", regn.name(), addr, wstrb, wdata)
                 : $sformatf("load %s (%h) data %h", regn.name(), addr, rdata);
  endfunction
endclass
