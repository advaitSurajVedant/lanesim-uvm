/* cpu_link.ld: linker script for the test programs of the cpu (src/components/cpu/README.md, memory map).
 * Everything sits in the RAM from address 0, where the core starts. The core sets the stack
 * pointer to the top of the RAM at reset. Sized for the default RAM_WORDS = 4,096 (16 KB). */
OUTPUT_ARCH(riscv)
ENTRY(_start)

MEMORY
{
  RAM (rwx) : ORIGIN = 0x00000000, LENGTH = 16K
}

SECTIONS
{
  .text : {
    *(.text.start)
    *(.text .text.*)
  } > RAM
  .rodata : {
    *(.rodata .rodata.* .srodata .srodata.*)
  } > RAM
  .data : {
    *(.data .data.* .sdata .sdata.*)
  } > RAM
  .bss (NOLOAD) : {
    . = ALIGN(4);
    __bss_start = .;
    *(.bss .bss.* .sbss .sbss.* COMMON)
    . = ALIGN(4);
    __bss_end = .;
  } > RAM
  _end = .;
  __ram_end = ORIGIN(RAM) + LENGTH(RAM);
}
