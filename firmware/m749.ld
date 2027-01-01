/*
    ChibiOS - Copyright (C) 2006..2018 Giovanni Di Sirio

    Licensed under the Apache License, Version 2.0 (the "License");
    you may not use this file except in compliance with the License.
    You may obtain a copy of the License at

        http://www.apache.org/licenses/LICENSE-2.0

    Unless required by applicable law or agreed to in writing, software
    distributed under the License is distributed on an "AS IS" BASIS,
    WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
    See the License for the specific language governing permissions and
    limitations under the License.
*/

/*
 * M74.9 resident-loader application layout. See docs/memory-layout-and-bootloader-details.md.
 * Keep the OEM stack below ram0; reserve boot intent and bootstrap RAM separately.
 */
MEMORY
{
    boot_intent (rw) : org = 0x20000000, len = 4
    boot_diagnostic (rw) : org = 0x20000040, len = 64
    option_ram (rwx) : org = 0x20001000, len = 4k
    mstack (rw) : org = 0x20020000 - __main_stack_size__, len = __main_stack_size__
    vectors (rx) : org = 0x08001000, len = 0x1000
    flash0 (rx) : org = 0x08002000, len = 0x5DFE0
    activation (rx) : org = 0x0805FFE0, len = 32
    flash1 (rx) : org = 0x08080000, len = 0x7FFFC
    flash2 (rx) : org = 0x00000000, len = 0
    flash3 (rx) : org = 0x00000000, len = 0
    flash4 (rx) : org = 0x00000000, len = 0
    flash5 (rx) : org = 0x00000000, len = 0
    flash6 (rx) : org = 0x00000000, len = 0
    flash7 (rx) : org = 0x00000000, len = 0
    ram0   (wx) : org = 0x20020000, len = 256k
    ram1   (wx) : org = 0x00000000, len = 0
    ram2   (wx) : org = 0x00000000, len = 0
    ram3   (wx) : org = 0x20020000, len = 0
    ram4   (wx) : org = 0x10000000, len = 0
    ram5   (wx) : org = 0x40024000, len = 0
    ram6   (wx) : org = 0x00000000, len = 0
    ram7   (wx) : org = 0x00000000, len = 0
}

/* For each data/text section two region are defined, a virtual region
   and a load region (_LMA suffix).*/

/* Flash region to be used for exception vectors.*/
REGION_ALIAS("VECTORS_FLASH", vectors);
REGION_ALIAS("VECTORS_FLASH_LMA", vectors);

/* Flash region to be used for constructors and destructors.*/
REGION_ALIAS("XTORS_FLASH", vectors);
REGION_ALIAS("XTORS_FLASH_LMA", vectors);

/* Flash region to be used for code text.*/
REGION_ALIAS("TEXT_FLASH", flash1);
REGION_ALIAS("TEXT_FLASH_LMA", flash1);

/* Flash region to be used for read only data.*/
REGION_ALIAS("RODATA_FLASH", flash0);
REGION_ALIAS("RODATA_FLASH_LMA", flash0);

/* Flash region to be used for various.*/
REGION_ALIAS("VARIOUS_FLASH", flash0);
REGION_ALIAS("VARIOUS_FLASH_LMA", flash0);

/* Flash region to be used for RAM(n) initialization data.*/
REGION_ALIAS("RAM_INIT_FLASH_LMA", flash0);

/* RAM region to be used for Main stack. This stack accommodates the processing
   of all exceptions and interrupts.*/
REGION_ALIAS("MAIN_STACK_RAM", mstack);

/* RAM region to be used for the process stack. This is the stack used by
   the main() function.*/
REGION_ALIAS("PROCESS_STACK_RAM", ram0);

/* RAM region to be used for data segment.*/
REGION_ALIAS("DATA_RAM", ram0);
REGION_ALIAS("DATA_RAM_LMA", flash0);

/* RAM region to be used for BSS segment.*/
REGION_ALIAS("BSS_RAM", ram0);

/* RAM region to be used for the default heap.*/
REGION_ALIAS("HEAP_RAM", ram0);

/* Reserve the boot intent across all C runtime initialization. Both OEM tokens
   (programming 0x4DF9123B, alternate/return 0xF9C74A52) survive startup. */
SECTIONS {
    .boot_intent (NOLOAD) : { KEEP(*(.boot_intent)) } > boot_intent
    .boot_diagnostic (NOLOAD) : { KEEP(*(.boot_diagnostic)) } > boot_diagnostic
    .m749_startup : { KEEP(*(.m749_startup)) } > flash1
    .m749_option_ram : ALIGN(4) {
        __m749_option_start__ = .;
        KEEP(*(.m749_option_ram))
        . = ALIGN(4);
        __m749_option_end__ = .;
    } > option_ram AT > flash1
    __m749_option_load__ = LOADADDR(.m749_option_ram);
    /* Claim waveform setup before the broad Trigger match below. These
       routines build the pattern at configuration time, outside the ISR. */
    .m749_trigger_setup : ALIGN(4) {
        *(.text.*init*P15TriggerWaveform*)
        *(.text.*configure*P15TriggerWaveform*)
    } > flash1
    /* Frequently executed control and interrupt code belongs in the AT32
       zero-wait window. Bound it to 128 KiB so all supported SRAM
       options (384/448/512 KiB) retain zero-wait instruction fetches.
       Match function sections so this also works with LTO partitions. */
    .m749_fast_text : ALIGN(4) {
        __m749_fast_text_start__ = .;
        *(.text.*Trigger*)
        *(.text.*trigger*)
        *(.text.*Shaft*)
        *(.text.*shaft*)
        *(.text.*EventQueue*)
        *(.text.*SingleTimer*)
        *(.text.*Pwm*)
        *(.text.*pwm*)
        *(.text.*Engine*)
        *(.text.*engine*)
        *(.text.*Injection*)
        *(.text.*injection*)
        *(.text.*Fuel*)
        *(.text.*fuel*)
        *(.text.*Ignition*)
        *(.text.*ignition*)
        *(.text.*Spark*)
        *(.text.*spark*)
        *(.text.*Map*)
        *(.text.*Sensor*)
        *(.text.*sensor*)
        *(.text.*Adc*)
        *(.text.*adc*)
        *(.text.ch*)
        *(.text._port*)
        *(.text.Vector*)
        *(.text.*perfEvent*)
        *(.text.*interpol*)
        *(.text.*getTime*)
        *(.text.*Rpm*)
        *(.text.*rpm*)
        *(.text.*Angle*)
        *(.text.*angle*)
        __m749_fast_text_end__ = .;
    } > flash0
    .m749_activation : { KEEP(*(.m749_activation)) } > activation
}

/* Generic rules inclusion.*/
INCLUDE rules.ld

ASSERT(ADDR(.vectors) == 0x08001000, "M74.9 vectors moved")
ASSERT(__main_stack_end__ == 0x20020000, "M74.9 initial SP moved")
ASSERT((Reset_Handler & ~1) == 0x08080000, "M74.9 reset entry moved")
ASSERT(ADDR(.boot_diagnostic) == 0x20000040 && SIZEOF(.boot_diagnostic) == 64,
       "M74.9 boot diagnostic reservation moved")
ASSERT(SIZEOF(.boot_intent) == 4, "M74.9 boot intent must be reserved")
ASSERT(SIZEOF(.m749_activation) == 32, "M74.9 activation descriptor missing")
ASSERT(SIZEOF(.m749_option_ram) > 0 && SIZEOF(.m749_option_ram) <= 4096,
       "M74.9 option routine must fit low SRAM")

ASSERT(__m749_fast_text_end__ <= 0x08020000, "M74.9 hot code exceeds zero-wait flash")
