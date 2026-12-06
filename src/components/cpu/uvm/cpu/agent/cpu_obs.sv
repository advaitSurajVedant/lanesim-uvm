// One thing a monitor saw. The scoreboard and the coverage read these, never the pins.
// Made with new(), not the factory: there are two per clock.
class cpu_obs extends uvm_object;
  `uvm_object_utils(cpu_obs)
  obs_kind_e    kind;
  longint       cyc;               // clock number since the start, the same in both monitors
  bit           rst_n;             // rst_n at this clock edge

  // OBS_CORE: the core's memory interface (probes), and OBS_RESET
  bit           valid;
  bit           instr;             // the request is an instruction fetch
  bit           ready;             // the wrapper's answer
  logic [31:0]  addr;
  logic [31:0]  wdata;
  logic [3:0]   wstrb;
  logic [31:0]  rdata;             // the read data the wrapper gives the core
  bit           trap;
  logic [31:0]  pc;                // the address of the core's instruction (coverage only)

  // OBS_PINS: the external bus and the status pins
  bit           bus_valid;
  bit           bus_ready;
  logic [31:0]  bus_addr;
  logic [31:0]  bus_wdata;
  logic [3:0]   bus_wstrb;
  logic [31:0]  bus_rdata;
  int unsigned  waits;             // a transfer that ends here: clocks it waited for bus_ready
  bit           done, pass, fail, fault;
  logic [31:0]  value;

  // OBS_STREAM: the input stream
  bit           in_valid;
  bit           in_ready;
  logic [31:0]  in_data;
  bit           take;              // a word is taken at this edge
  bit           b2b;               // a take with in_valid high in every clock since the take before

  function new(string name = "cpu_obs");
    super.new(name);
  endfunction
endclass
