# M74.9 USD patcher

Standalone RAM maintenance payload, separate from normal startup and upload.
The two supported profiles preserve FAP and every other USD halfword except
EOPB0. The payload accepts 00FF or the profile's target option. If already
at the target it returns without erasing.

| OEM | Loader CRC | Application CRC | Static RAM end | FAP | Target EOPB0 |
| --- | --- | --- | --- | --- | --- |
| I835GC02_w2349b1 | E3186D26 | 72BA8571 | 20019E00 | 5AA5 | FFFF (erased for first boot) |
| I862BA02_w2309v4 | D7B6B894 | B167C266 | 20019320 | FFFF | 05FA (384 KiB) |

The [I835 operator](https://github.com/rusefi/rusefi/issues/10938) reported
successful inspection, apply and verification of all 4096 bytes. First-boot
RAM setup is separate. To exercise the bundled Thumb image with Unicorn 2
and the I835 backups, run
`python3 tests/validate_usd_patcher.py FULL.bin USD.bin` from the board root.

An earlier payload passed live erase/restore and result retrieval on one I862
unit on 2026-11-09. After a user-reported physical power cycle, stock
application diagnostics and duplicate full-page reads confirmed option
retention on this unit. High-RAM runtime operation, watchdog timing margins
and recovery from interrupted programming are not qualified. Use the [maintenance guide](../../docs/usd-patcher.md) for the CLI
and console workflow, requirements and failure handling.

## Build and packaging

Requires Arm GNU Toolchain 14.2.Rel1 (GCC 14.2.1):

```sh
make -C firmware/usd_patcher CROSS_COMPILE=/path/to/bin/arm-none-eabi-
make -C firmware/usd_patcher check-bundle CROSS_COMPILE=/path/to/bin/arm-none-eabi-
```

The build produces a 1952-byte raw image. Java bundles
`java-custom-ui/src/main/resources/usd_patcher_2001ba00.bin` and checks its
length and SHA-256 before adapter access. Expected SHA-256:
`c18b7049164767e4f1bdebb53020edea99f193bc6d977815dc9c5e832e5a048e`.
The source rebuild must match that resource. Deliberate payload updates require
reviewing the resource and Java integrity constant together. No ARM toolchain
is needed for the ordinary Java/console build. Do not package a shortened
poll-limit test build.

## Runtime contract

| Region | Address / size |
| --- | --- |
| Code / inspect entry | 2001BA00, exact BIN length |
| Apply entry | 2001BA04 |
| Original snapshot | 2001A000, 4096 bytes |
| Inverse snapshot | 2001C400, 4096 bytes |
| Apply command | 2001B400, 32 bytes |
| Current result | 2001B440, 64 bytes |
| Temporary vectors | 2001B600, 256 bytes |
| Private stack | 2001D400..2001E3FF |
| Reset-retained result | 20000040, 64 bytes |

Requires privileged thread mode on MSP, aligned caller SP in
2001E440..20020000 and MCU 70084540. The payload recomputes both complete
CRC domains, compares their stored words and checks the corresponding RAM
boundary. The snapshot lies above both OEM static RAM areas. The linker
limits code to 2001BA00..2001C3FF. The reader can overwrite the inverse
snapshot after the patcher returns. It needs only the original and report.

The raw FAP halfword and latched protection state must agree with the
profile. USDERR must be clear, debugger inactive, SLIB disabled and both
flash banks idle. I862 never programs FAP. I835 requires inactive protection
and restores 5AA5 first after erase, following the [Artery driver](https://github.com/ArteryTek/AT32F435_437_Firmware_Library/blob/master/libraries/drivers/src/at32f435_437_flash.c).
The I835 restore skips EOPB0 so its raw value stays FFFF. Writing FF as
data would produce 00FF again.

Inspection snapshots the entire raw 4096-byte USD page and its inverse, checks
defined-field encodings and returns to the caller. Table 5-5 reserved byte
ranges 012..013, 01C..033 and 044..04B bypass format and all-FFFF erase checks.
Their full raw halfwords are saved, then written unchanged if erase changed
them; already-matching reserved halfwords need no write. Defined fields still
use normal data/complement programming. Exact final readback includes every
reserved byte; an ignored or transformed reserved write fails verification.
Hardware acceptance of arbitrary reserved raw writes is not established.
No option unlock/erase/program occurs in inspection. Apply requires a separate
32-byte command matching the freshly captured page CRC and original EOPB0.
Only verified success resets into the resident loader. Post-erase failures park
in RAM while feeding the independent watchdog; there is no CAN recovery server.
External/window watchdog behavior and power-loss recovery are not provided.

`payload.h` defines the command/result ABI. Words are little endian; checksums
use CRC-32/MPEG-2 (polynomial 04C11DB7, initial FFFFFFFF, no reflection or final
XOR). The retained record replaces the normal boot diagnostic and does not
contain a sequence number. It cannot establish its own age or survive power
loss reliably. The complete original page must be saved off-device before
apply; the loader clears the high-RAM snapshot during reset.
