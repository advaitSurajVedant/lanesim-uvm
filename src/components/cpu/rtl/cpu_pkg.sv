// cpu_pkg: the memory map of the cpu component and its planted bugs, shared by its modules and its
// testbench. src/components/cpu/README.md is the specification.
//
//   0x0000_0000 up           RAM, RAM_WORDS words of 32 bits (the RAM_WORDS parameter of cpu)
//   0x4000_0000              status register: bit 0 done, bit 1 pass, bit 2 fail
//   0x4000_0004              value register
//   0x4000_0008              IN_DATA: a read takes the next word of the input stream, waiting
//                            for in_valid; a write is ignored
//   0x4000_000C              IN_STATUS: bit 0 = in_valid; a write is ignored
//   0x8000_0000 and above    the external bus, address passed through unchanged
//   anything else            unmapped: reads 0, sets fault
//
// The core only ever puts word addresses on its memory interface (bits 1:0 are 0). Byte and
// half-word accesses select their bytes with the byte enables.
package cpu_pkg;

  localparam logic [31:0] STATUS_ADDR = 32'h4000_0000;
  localparam logic [31:0] VALUE_ADDR  = 32'h4000_0004;
  localparam logic [31:0] IN_DATA_ADDR   = 32'h4000_0008;
  localparam logic [31:0] IN_STATUS_ADDR = 32'h4000_000C;

  localparam int STATUS_DONE = 0;      // bits of the status register
  localparam int STATUS_PASS = 1;
  localparam int STATUS_FAIL = 2;

  typedef enum logic [2:0] {
    REGION_RAM    = 3'd0,
    REGION_STATUS = 3'd1,
    REGION_VALUE  = 3'd2,
    REGION_EXT    = 3'd3,
    REGION_NONE   = 3'd4,              // unmapped
    REGION_IN_DATA   = 3'd5,           // the input stream's word
    REGION_IN_STATUS = 3'd6            // the input stream's status
  } region_e;

  // The region of a word address, for a RAM of ram_words words.
  function automatic region_e region_of(logic [31:0] addr, int unsigned ram_words);
    if (addr[31])                                return REGION_EXT;
    if ({2'b00, addr[31:2]} < 32'(ram_words))    return REGION_RAM;
    if (addr == STATUS_ADDR)                     return REGION_STATUS;
    if (addr == VALUE_ADDR)                      return REGION_VALUE;
    if (addr == IN_DATA_ADDR)                    return REGION_IN_DATA;
    if (addr == IN_STATUS_ADDR)                  return REGION_IN_STATUS;
    return REGION_NONE;
  endfunction

  // Planted bugs, for checking that the tests catch them: bit k of the BUGS parameter of cpu
  // switches bug k on. BUGS = 0 (the default) is the cpu as specified. All are in the wrapper;
  // the core is never changed.
  localparam int BUG_BYTE_ORDER = 0;   // the RAM's byte enables in the wrong order (bit 0 writes byte 3)
  localparam int BUG_EXT_RDATA  = 1;   // an external read returns the RAM's read data
  localparam int BUG_VALID_DROP = 2;   // bus_valid only in the first clock of a transfer
  localparam int BUG_STATUS_VAL = 3;   // a status write also writes value
  localparam int BUG_NO_FAULT   = 4;   // an unmapped access does not set fault
  localparam int BUG_RAM_ALIAS  = 5;   // RAM decoded from addr[31:30] only: unmapped addresses
                                       // below 0x4000_0000 reach the RAM, wrapped
  localparam int BUG_TRAP       = 6;   // fault does not follow the core's trap
  localparam int BUG_IN_NOWAIT  = 7;   // a read of IN_DATA does not wait for in_valid
  localparam int BUG_IN_TWICE   = 8;   // in_ready stays high one clock after a read of IN_DATA
                                       // ends: a word offered back to back is taken and lost
  localparam int N_BUGS         = 9;

endpackage
