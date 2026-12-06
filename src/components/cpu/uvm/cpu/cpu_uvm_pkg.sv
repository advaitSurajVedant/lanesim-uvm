// cpu_uvm_pkg: a UVM environment that checks the cpu's wrapper clock by clock.
//
// The bus responder plays the external bus; the stream driver plays the source of the input
// stream. The core monitor reports, every clock, the request
// the core makes on its memory interface and the answer the wrapper gives it (probes inside the
// cpu). The pin monitor reports the external bus and the status pins, the stream monitor the
// input stream. The scoreboard's model of
// the memory map predicts from the core's requests what the wrapper must do, and compares.
//
//                 +-------------------------------------------------------------------+
//                 | cpu_env                                                           |
//   test          |                  +-------+ <--- stream --- stream agent            |
//    |            |   program  ----> |  cpu  | <--- bus ---> bus responder            |
//    v            |   (RAM, in reset)+-------+                 pin monitor            |
//  vseq --> vsqr -|                      | probe                   |                  |
//                 |                 core monitor ---> cpu_scoreboard (memory-map model)|
//                 |                                   cpu_coverage                    |
//                 +-------------------------------------------------------------------+
//
// The model is written from src/components/cpu/README.md (memory map, transfers, input stream,
// reset, faults) and knows
// nothing about the wrapper's RTL. The core itself is not modelled.
package cpu_uvm_pkg;
  import uvm_pkg::*;
  `include "uvm_macros.svh"

  localparam int RAM_WORDS = 4096;        // RAM_WORDS of the cpu under test (16 KB)

  // The mailbox: the first words of the external bus. A sequence presets them in the bus
  // responder's memory; the test programs read their knobs there (prog/cpu_prog.h).
  localparam logic [31:0] MBOX_MODE  = 32'h8000_0000;
  localparam logic [31:0] MBOX_SEED  = 32'h8000_0004;
  localparam logic [31:0] MBOX_COUNT = 32'h8000_0008;
  // prog/cpu_stream.c stores the words it read from the input stream here: the count, then the words
  localparam logic [31:0] STREAM_ECHO = 32'h8000_4000;

  // One thing a monitor saw.
  typedef enum {
    OBS_CORE,           // every clock: the core's request and the wrapper's answer (probes)
    OBS_PINS,           // every clock: the external bus and the status pins
    OBS_STREAM,         // every clock: the input stream
    OBS_RESET           // rst_n went low: what the core was doing (coverage)
  } obs_kind_e;

  // The regions of the memory map (src/components/cpu/README.md), as the model decodes them.
  typedef enum {MAP_RAM, MAP_STATUS, MAP_VALUE, MAP_IN_DATA, MAP_IN_STATUS, MAP_EXT, MAP_NONE} map_region_e;

  // What a run of a program must end in.
  typedef enum {
    END_PASS,           // done and pass, no fault
    END_PASS_FAULT,     // done and pass, and fault (an unmapped access on purpose)
    END_TRAP,           // fault from a trap: the core stops
    END_NONE            // stopped by the sequence (a reset in the middle)
  } end_e;

  // The cause of a fault, for coverage.
  typedef enum {
    CAUSE_UNMAPPED_READ, CAUSE_UNMAPPED_WRITE, CAUSE_ILLEGAL, CAUSE_MISALIGNED
  } cause_e;

  // What the core was doing when rst_n went low, for coverage.
  typedef enum {RST_IDLE, RST_RAM, RST_EXT_WAIT, RST_IN_WAIT, RST_OTHER} rst_when_e;

  // A request to load a hex file into the cpu's RAM. tb_cpu_top serves it on the next falling
  // edge of clk and clears req. (In this simulator a virtual interface cannot carry a string
  // or an event, so the request goes through this class.)
  class cpu_ram_load;
    static string file = "";
    static bit    req  = 1'b0;
  endclass

  `include "uvm/cpu/agent/cpu_cfg.sv"
  `include "uvm/cpu/agent/cpu_obs.sv"
  `include "uvm/cpu/agent/cpu_bus_responder.sv"
  `include "uvm/cpu/agent/cpu_pin_monitor.sv"
  `include "uvm/cpu/agent/cpu_bus_agent.sv"
  `include "uvm/cpu/agent/cpu_stream_item.sv"
  typedef uvm_sequencer #(cpu_stream_item) cpu_stream_sequencer;
  `include "uvm/cpu/agent/cpu_stream_driver.sv"
  `include "uvm/cpu/agent/cpu_stream_monitor.sv"
  `include "uvm/cpu/agent/cpu_stream_agent.sv"
  `include "uvm/cpu/agent/cpu_core_monitor.sv"
  `include "uvm/cpu/env/cpu_model.sv"
  `include "uvm/cpu/env/cpu_coverage.sv"
  `include "uvm/cpu/env/cpu_scoreboard.sv"
  `include "uvm/cpu/env/cpu_vsqr.sv"
  `include "uvm/cpu/env/cpu_env.sv"
  `include "uvm/cpu/env/cpu_skip_name_check.sv"
  `include "uvm/cpu/seq/cpu_stream_seq.sv"
  `include "uvm/cpu/seq/cpu_vseq_base.sv"

endpackage
