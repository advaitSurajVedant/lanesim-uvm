/* cpu.h: the cpu's register addresses, for any program that runs on it (src/components/cpu/README.md,
 * memory map). The firmware in src/fw/ and the test programs in uvm/prog/ include it. */
#ifndef CPU_H
#define CPU_H

#define STATUS     (*(volatile unsigned *)0x40000000u)   /* bit 0 done, bit 1 pass, bit 2 fail */
#define VALUE      (*(volatile unsigned *)0x40000004u)
/* IN_DATA: read it with whole-word loads only. A narrower load also takes a whole word. */
#define IN_DATA    (*(volatile unsigned *)0x40000008u)
#define IN_STATUS  (*(volatile unsigned *)0x4000000Cu)   /* bit 0: a word is offered */
#define EXT_BASE   0x80000000u                           /* the external bus, up to 0xFFFF_FFFF */

#endif
