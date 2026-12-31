# M74.9 firmware uploader

New builds use M749ACT3: one software HEX/SREC payload supports the known I812,
I832 and I865 loader profiles. The CLI detects the target before erase; it preserves
the loader, identity, pairing data and the complete 0x08060000-0x0807FFFF gap.
I812 calibration starts at 0x08069000, I832/I865 at 0x08060000. The application selects
the retained calibration CRC domain from the validated loader CRC. Unknown
I8xx profiles are rejected. Legacy M749ACT1 software remains I865-only;
M749ACT2 supports I812/I865. I832 requires both rebuilt firmware and uploader.

| Known OEM build | Loader CRC | M749ACT3 software |
| --- | --- | --- |
| I812NA01_w2243v21 | 4F256CD9 | Supported |
| I812TA01_w2243v21 | 4F256CD9 | Supported |
| I832GA01_w2304v2 | E3186D26 | Supported |
| I865LB52_w2404b1 | D7B6B894 | Supported |

These are four recognized builds across three loader profiles. The application
needs at least 384 KiB of SRAM. New firmware includes an early bootstrap that
configures an erased OEM RAM option automatically on first boot, so the
installation can use the existing CAN upload without a debugger. The loader
preflight does not inspect options; the firmware handles them before C startup.
Compatibility is checked against the resident loader and MCU options, not
inferred from the firmware name.
The production payload passes the C++ activation checker over all four full
backups, including corruption checks and retention of every non-software byte.
Offline I832 checks also cover programming and metadata/reset/boot selection.
See [overlay results](evidence/i832-activation/firmware-overlays.json).

The first I832 hardware upload (software CRC 2EE6A467) transferred correctly,
but J-Link showed a HardFault during C++ constructors before activation. Its
erased EOPB0 option selected only 128 KiB of SRAM. After programming that option
to 384 KiB, the same installed image completed activation and reported ready,
software CRC 2EE6A467, retained calibration CRC D7BA65B9 and normal marker
43A0C212 over CAN, including after a software reset and a physical power cycle.
See [bench evidence](evidence/i832-jlink/README.md).

### Automatic RAM configuration on first boot

Firmware containing `m749PrepareRam` in `firmware/boot_ram.cpp` handles the
erased EOPB0 halfword FFFF at 0x1FFFC010, which selects only 128 KiB on this MCU.
Earlier M749ACT3 images, including software CRC 2EE6A467, do not have this
bootstrap; use a newly built HEX/SREC for CAN-only conversion.

Before touching application RAM, the bootstrap uses the OEM's low SRAM stack
and checks the supported MCU ID, option complement, access protection and SLIB
state. Valid 384/448/512 KiB settings proceed without changes. For erased EOPB0,
it validates the software, retained calibration and loader CRCs and boot intent,
copies a small programming routine into low SRAM, writes FA and verifies the
hardware-generated complement 05. It also compares a CRC of every other USD
byte before and after the write. It uses no option erase and resets through the
resident loader before entering normal C startup. The usual application CRC,
marker, readiness and second-reset checks then complete the CAN upload.

Non-erased options selecting less than 384 KiB, malformed option complements,
unsupported hardware/protection settings and programming errors return to the
resident programming loader. They never trigger a whole-option-page rewrite.
The HEX/SREC still contains only the two software ranges; the bootstrap is
part of that software. No new CAN service or uploader write range is needed.

The compiled bootstrap passes native Thumb execution with only 128 KiB SRAM
mapped, including all three OEM loader profiles and injected failures. On
2026-10-03, the I832 CAN-only installation of CRC A470151C completed the RAM
bootstrap and activation. After the upload, J-Link confirmed both software
ranges matched the payload and only the EOPB0 halfword differed from the saved
OEM options (FFFF -> 05FA). The uploader initially stopped on a transient
SLCAN rejection during readiness polling; the application subsequently reported
all expected CRCs and the normal marker. The corrected polling also passed a
live reset check. A physical power cycle of this image remains a bench check.
See [installation evidence](evidence/i832-startup-poll/README.md).
See [bootstrap validation](../tests/validate_boot_ram.py) and
[restore dev unit to OEM](restore-dev-unit-to-oem.md) for setting up that test.

Check a payload against the connected ECU without writing flash:

```sh
bash bin/m749-cli.sh --check-target ext/rusefi/firmware/build/rusefi.hex --slcan auto
bash bin/m749-cli.sh --upload ext/rusefi/firmware/build/rusefi.hex --slcan auto
```

The first command enters session 02 and checks authentication, loader sentinels,
payload compatibility, the retained CRC trailer and journal space. It sends no
erase/download, metadata write or reset; the loader can later time out back to
the OEM application. The second command performs the update. Both also accept
`--socketcan can0` on Linux or `--channel PCAN_USBBUS1` on native Windows or macOS. I865 paired authorization still uses
`--pair-file` or `--immo-backup` when needed; those credentials do not apply to
I812. Calibration-only uploads remain I865-only.

On 2026-09-24 the I812TA01_w2243v21 bench passed the complete SLCAN preflight
without a pairing credential. Its retained CRC was A5EC33E0 and journal slot 0
was empty. Subsequent identification confirmed OEM session 01 and the same ECU
identity. The historical M749ACT2 image passed software checks for both profiles;
that preflight did not establish physical upload or power-cycle success.

For a complete main-flash backup over SLCAN, Linux SocketCAN or Windows/macOS PCAN, see
[the flash-reader guide](cli-flash-reader.md).

The Java CLI programs the supported OEM resident loaders over standard CAN IDs
0x7E0/0x7E8 at 500 kbit/s. The Swing tab's **Flash rusEFI / Update rusEFI** button
uses the same uploader; see [the UI guide](../readme.md#m749-java-ui). The CLI
and the application activation routine pass their software checks. Normal
paired IMMO authorization and programming-session
entry have been validated on the restored I865 bench using native Windows PCAN.
The first live upload transferred every software byte and restored the normal
boot marker, but a scheduler-priority startup error prevented CAN readiness
confirmation. The corrected image (CRC D30E5B07) now reports all activation values correctly
after a bench power cycle, with the OEM loader regions preserved. Recovery from
power interruption during flashing remains unvalidated.

## Commands

If an upload stops while checking application readiness, retain its log and run
**Scan / query again** or `--identify` before another upload. F186=02 reports the
resident programming session; F189 containing the uploaded CRC is programming
history, not evidence that rusEFI started. A SLCAN BELL/rejected-transmission
error is an adapter transport failure, not an ECU activation status.

The uploader logs each failed F1A0 readiness poll, including negative-response
codes, timeouts or unexpected status values. It makes up to 60 read-only polls,
with one second between unsuccessful attempts (response timeouts add to this
wait). Keep ECU power on throughout activation. On an OEM-option I832, software
C3A32B44 took 27.7 seconds to validate its images before programming the RAM
option, resetting and starting application CAN. The earlier ten-poll limit
could report failure while this valid first boot was still in progress.
A SLCAN BELL rejection is retried within this startup window.
Other transport/protocol errors stop immediately. BELL during programming,
metadata writes, CRC/marker checks or reset also stops immediately; these
requests are never automatically retried. Failures retain their cause and do
not request a recovery reset.

Identify either OEM firmware or rusEFI without a power cycle:

```bat
bin\m749-cli.bat PCAN_USBBUS1
```

The CLI first makes read-only UDS queries on 7E0/7E8. An exact reply to private
DID F1A4 containing four ASCII bytes `rEFI` identifies rusEFI. Older M74.9
images are recognized by F1A0 = 4D740101 (M749ACT1 ready) or 4D740100
(M749ACT1 not ready). Silence and unrelated replies do not identify firmware.
Each optional query has a two-second timeout. If neither identity matches,
the CLI checks OEM session/software/part DIDs without changing sessions or authenticating.

When `--pair-file` or `--immo-backup` is supplied for programming, a recognized
M749ACT1 application skips OEM startup authentication: no power cycle is needed.
A generic rusEFI identity alone does not establish OEM-loader support, so that
case stops before authorization. Activation readiness remains a separate check
after programming; identity alone does not prove successful activation.

The shared rusEFI identity service is compiled with `EFI_UDS=TRUE` (default
false; enabled for the upstream M74.9 board). The board checkout's pinned
rusEFI submodule must include that service before building a new F1A4-capable
image. Existing M749ACT1 images work with this CLI through F1A0.

Every CLI output line starts with elapsed whole seconds since CLI startup,
for example `[  12] Transfer ...`. This also applies to errors and library logs.

The M74.9 console tab also saves its operation messages in the normal
`console/logs/efi_log_*.log*` files. These include build identifiers, connection
settings, firmware details, ECU identification, transfer/verification progress,
metadata and reset acknowledgements, readiness replies and activation CRC/marker
values. Upload and file-transfer exceptions include their stack traces. Messages
are saved before queued UI updates, so removing the tab does not discard a final
failure or interruption. Keep the complete log from the failed attempt when
reporting a problem; older consoles may show M74.9 details only in Messages.

Build with Java 11 and the checked-in Gradle wrapper:

```sh
bash compile_firmware.sh
bash bin/m749-cli.sh --upload ext/rusefi/firmware/build/rusefi.hex --dry-run
bash bin/m749-cli.sh --list
bash bin/m749-cli.sh --upload ext/rusefi/firmware/build/rusefi.hex --channel PCAN_USBBUS1
```

On native Windows, use `bin\m749-cli.bat` with the same arguments and Windows
file paths. Install the PEAK driver and matching PCAN-Basic/JNI libraries.
Windows DLLs cannot be used from a WSL JVM. Use SLCAN or SocketCAN for Linux live access.

### macOS PCAN

PEAK ships no macOS driver. The rusEFI submodule provides `libpcanbasic_jni.dylib`,
a JNI bridge onto MacCAN's user-space `libPCBUSB`, and `bin/m749-cli.sh` passes
`java.library.path` so Java finds it. Install MacCAN first:

```sh
brew tap mac-can/maccan && brew install pcbusb
bash bin/m749-cli.sh --list
bash bin/m749-cli.sh --identify --channel PCAN_USBBUS1
bash bin/m749-cli.sh --upload rusefi.hex --channel PCAN_USBBUS1
```

Plug the adapter in before the first command: MacCAN has been seen to stay unable
to claim an adapter that was connected after a failed open until Java restarts.
MacCAN is single-client, so close other PCAN software first. With a bridge that
cannot report channel conditions, `--list` and `--channel auto` show
`PCAN_USBBUS1 (assumed)` instead of enumerating adapters; a missing adapter is
only reported when the channel is opened, and `--channel PCAN_USBBUSn` opens
another USB channel explicitly. A bridge built from the current upstream source
enumerates channels like Windows. Live macOS PCAN transfers still need bench
validation.
The launchers retain the caller's working
directory and preserve quoted paths containing spaces.

### Linux SocketCAN

Configure the selected Linux CAN interface at 500 kbit/s before opening the CLI:

```sh
sudo ip link set can0 down
sudo ip link set can0 type can bitrate 500000
sudo ip link set can0 up
bash bin/m749-cli.sh --identify --socketcan can0
bash bin/m749-cli.sh --check-target rusefi.hex --socketcan can0
bash bin/m749-cli.sh --upload rusefi.hex --socketcan can0
```

`--socketcan IFACE` selects one explicit interface without scanning serial or
PCAN devices. It also works with `--read-flash`, `--read-byte` and `--read-pair`,
and with existing credential options. Use only one transport selector per command.
`--socketcan can0` alone performs read-only identification. `--list` continues
to list PCAN channels; use `ip -details link show` to inspect Linux interfaces.

The CLI uses rusEFI's JavaCAN backend, with its Linux x86_64 native library
included in the runtime. It does not configure bitrate or change interface
state. Other CPU architectures need the matching JavaCAN native library.
Under WSL, the adapter must be exposed as a CAN interface in the Linux kernel;
Windows PEAK DLLs do not provide that interface. SocketCAN receives diagnostic
and paired-authorization frames on one socket and disables own-message echo.
Physical SocketCAN ECU transfers still need bench validation.

The launcher builds `:custom-java-ui:installM749Cli`, then runs
`com.rusefi.m749.M749Cli` directly with the installed runtime JARs. A missing
adapter/native library does not prevent `--help` or `--dry-run`.

Software HEX and SREC are equivalent inputs. Unsupported BIN, ELF, sparse images,
overlaps, mixed software/calibration domains, bad record checksums, missing
terminators, invalid vectors and bad CRC trailers are rejected before opening
an adapter. Software upload also requires a supported `M749ACT1`, `M749ACT2` or `M749ACT3` descriptor;
new builds emit `M749ACT3`. Supported OEM full-flash BIN files use the restore
path below. PCAN uploads accept a named channel or `--channel auto` when exactly one
available channel exists; upload never tries another ECU after a failure.

## Shared transport options

Every hardware action uses the same connection parser and defaults, including
`--identify`, implicit identification, `--read-flash`, `--read-byte`, `--read-pair`,
`--check-target`, `--upload` and `--write-flash`. Offline `--export-pair` needs no
connection options; `--list` lists PCAN channels without opening them.

| Option | Default and behavior |
| --- | --- |
| Connector | `--slcan auto` if no selector is supplied |
| `--slcan PORT` | Explicit serial port, or `auto` requiring one detected SLCAN adapter |
| `--channel CHANNEL` | Explicit available PCAN channel, or `auto` requiring one available channel |
| `--socketcan IFACE` | Explicit Linux interface already up at 500 kbit/s; no `auto` |
| `--serial-baud BAUD` | 115200, SLCAN only; 9600..4000000 for explicit ports |
| `--slcan-bus BUS` | 1, SLCAN only; tagged adapters can use 1..3 |
| `--block-size BS` | 16 received ISO-TP frames per block; 0..255, zero means unlimited |
| `--stmin MS` | PCAN/SocketCAN: 1 ms; SLCAN: at least 3 ms, increased for slower serial baud. Explicit range 0..127 |

SLCAN auto discovery uses 115200; choose an explicit port for a different baud.
Duplicate options, conflicting selectors, invalid values and serial settings on
nonserial connectors are rejected before adapter access. PCAN auto never tries
multiple ECUs to find one willing to accept a write. A positional PCAN channel
remains an alias for `--channel CHANNEL`; no arguments now identify via SLCAN auto.

```sh
bash bin/m749-cli.sh --identify --slcan /dev/ttyACM0 --serial-baud 57600 --slcan-bus 2
bash bin/m749-cli.sh --check-target rusefi.hex --slcan /dev/ttyACM0 --serial-baud 57600 --slcan-bus 2
bash bin/write-flash.sh rusefi.hex --slcan /dev/ttyACM0 --serial-baud 57600 --slcan-bus 2
bash bin/write-flash.sh rusefi.hex --channel auto --block-size 8 --stmin 2
```

The UI's Connector row and transport settings feed this same connection model
for identification, bundled updates, backup reads and selected-file writes.
`--check-target` also accepts `--calibration`, matching calibration upload mode.

The adapter status and ECU identification are separate. If the adapter opens
but ECU identification fails, the UI keeps it marked **detected**, shows the
query error, and leaves installed firmware **unknown**. An automatically
selected port is retained for **Scan / query again** and file operations.
**Unavailable** means adapter access failed; the detail line and Messages
include the reason, such as discovery failing to stop or a serial port failing
to open. Adapter detection alone does not confirm ECU identity or update support.

An OEM response with an unfamiliar or unavailable software version shows
**OEM firmware installed - unknown build**, followed by the explicit label
**please backup OEM and share it with the rusEFI team**. Use **Read flash...**
to save the backup. The prompt clears when another firmware identity is queried
or the connector changes; an unanswered ECU query alone does not identify OEM.
Known versions are I812NA01_w2243v21, I812TA01_w2243v21, I832GA01_w2304v2 and
I865LB52_w2404b1. Recognition requires the full version, ignoring trailing NUL
or space padding; loader compatibility is still checked separately before erase.

## Selected-file writes

`write-flash.sh` / `write-flash.bat` invoke `m749-cli --write-flash FILE`.
The action shares the uploader with `--upload` and the UI's **Write firmware...**
button. With no transport selector, `--write-flash` selects exactly one SLCAN
adapter automatically. `--upload` uses the same options and defaults.
Quoted filenames retain spaces. `--dry-run` validates without opening an adapter.

```sh
bash bin/write-flash.sh rusefi.hex --dry-run
bash bin/write-flash.sh rusefi.srec --slcan /dev/ttyACM0
bash bin/write-flash.sh "OEM full backup.bin" --dry-run
bash bin/m749-cli.sh --check-target "OEM full backup.bin" --socketcan can0
bash bin/write-flash.sh "OEM full backup.bin" --channel PCAN_USBBUS1
```

HEX/SREC software updates use the existing activation contract and preserve
calibration. OEM BIN input must contain exactly 0x3F0000 bytes mapped from
0x08000000 and have a supported I812/I832/I865 loader CRC, valid boot/software/
calibration CRCs and valid OEM application vectors: initial stack word
`00000000` or `20020000`, with reset vector `08080001`. The stack word is an
application property and does not select the loader profile. I812 calibration
starts at 0x08069000; I832 and I865 start at 0x08060000. Partial 2 MiB dumps, unsupported
profiles, rusEFI BIN backups and corrupt images are rejected before adapter
access. Use addressed HEX/SREC for rusEFI updates. `--calibration` is incompatible
with OEM BIN because restoring OEM software requires its matching calibration.

I832GA01 is identified by loader CRC E3186D26 and compatibility bytes at
0x08201E2C, 0x08201D84 and 0x08204B7C. Its OEM application vectors are
00000000/08080001. Support covers OEM BIN application/calibration restores and
M749ACT3 rusEFI software installation. M749ACT1/M749ACT2 software and
calibration-only payloads remain rejected on I832 before erase.

I815NB02 uses the I832 loader contract (E3186D26) with application vectors
20020000/08080001. I862BA02 uses the I865 loader contract (D7B6B894) with
00000000/08080001. Both full BINs pass file validation under their existing
loader profiles. No separate I815/I862 loader profile is required. This does
not establish programming-session admission, paired-credential support or
vehicle CAN compatibility. `--immo-backup` remains restricted to its supported
paired I865 backup. Replacement HEX/SREC files still require stack 20020000.

OEM restore writes only 0x08001000..0x080FFFFF, including calibration. The rest of
the source file is not copied to the ECU: the boot page, resident loader, identity,
paired credentials, EEPROM and rusEFI storage remain those of the connected ECU.
The existing programming-history transaction still appends one record and the
OEM application manages its boot-validity state. This is an application restore,
not a whole-chip clone. Use a backup appropriate for this ECU and calibration.
The connected loader profile must match the backup; a profile mismatch stops
before any erase. Credential options remain optional and retain their existing
I865-only scope; the input BIN is not implicitly used as a credential.

Transfer verification uses additive block checksums, or exact individual-byte
comparisons with `--verify-bytes`. The OEM completion path then verifies the six
programming records, requests reset and requires F186=01, confirming return to
the application. OEM applications do not expose rusEFI's activation CRC/marker
DIDs, so this path does not claim those checks or a cold power-cycle test.
OEM BIN restore has automated protocol coverage and offline validation against
I812NA01, I812TA01, I832GA01, I865LB52, I815NB02 and I862BA02 full backups;
live CAN restoration and cold boot remain untested.

For the paired I865 bench that rejects programming entry with NRC 22, add the
original full backup as the credential source:

```bat
bin\m749-cli.bat --upload rusefi.hex --channel PCAN_USBBUS1 --immo-backup "bin\Read_FULLFLASH_I865LB52_w2404b1____(240626_103727).bin"
```

The console tab keeps its original controls and uses the local cache at
`~/.rusefi/m749/I865LB52_w2404b1_8450094615.pair` for the exact I865
software/part identity. It logs the absolute path, known-byte count and
whether it reused the 24/24 file or populated missing bytes. A missing or
sparse cache invokes the existing `--read-pair` path over the selected CAN
adapter before upload. That path verifies saved indices and reads missing
bytes from the live ECU using single-byte FF01 checksums; no backup bytes are
copied into the cache. Each verified index is saved immediately. In resident
loader session 02, F189 may be unavailable, so the tab can select this path
using F186=02 and F192=8450094615; the reader then checks the I865 loader
profile. Messages and `console/logs/efi_log_*.log*` record all cache decisions
and errors without printing pairing bytes.

A paired I865 in application session 01 may reject 10 02 before FF01 is
available. An incomplete cache cannot authenticate its own startup exchange;
the tab reports the entry failure and does not upload. On the live bench,
J-Link wrote only the programming token to SRAM and reset into loader session
02. The existing `--read-pair` CLI then read all 24 bytes from live OEM flash
over CAN in 19 seconds, without a credential, erase or download request. The
ECU subsequently returned to OEM application session 01. Keep the cache
outside the public bundle and repository.

`--immo-backup` is optional and currently accepts only the validated backup
with SHA-256 `ac052cd5cacf0385b4c2de794f6b1ad476e3f9f1badab5b8c54619854e428b39`.
It reads the paired key locally; it does not program the backup, change pairing
or disable the immobilizer. Its file length and hash are checked before opening
the adapter, including during `--dry-run`. Key bytes are never printed.

If the ECU already reports programming session 02, the CLI proceeds directly
to the existing loader checks. Otherwise wait for `IMMO listener ready`, then
cycle the ECU bench power while leaving the CAN adapter connected. The listener waits up
to 60 seconds, proves the normal 713/714 exchange, sends the encrypted permission
message and verifies its acknowledgement before allowing the uploader to run.
An existing peer, wrong proof, wrong acknowledgement or timeout stops the attempt
before any flash request. It sends no ignition/cranking simulation or key-learning
messages. This is a paired bench entry route, not a universal OEM credential.

## Single-byte reads and indexed pair files

Read one byte through the loader's FF01 checksum comparison:

```bat
bin\m749-cli.bat --read-byte 0x08000004 --channel PCAN_USBBUS1
```

Addresses are hexadecimal, with optional `0x`, within `0x08000000..0x083EFFFF`.
The command checks the current session, requests session 02 if needed, completes
loader SecurityAccess and checks the I865 loader profile. Accepted programming
entry can reset the ECU into its loader. Rejected entry stops the operation.
No erase, download, metadata write or recovery reset is requested.

The reader tries one-byte sums 0..255. After a match it requires a deliberately
wrong candidate to fail before returning the value. This takes at most 257
checksum requests per unknown byte, plus setup. A timeout, malformed reply or
failed control stops the read; it is never recorded as a zero or FF byte.

For a locked application, add `--pair-file KNOWN.pair` or
`--immo-backup PAIRED_FULLFLASH.bin` to a read command. The CLI then runs its
60-second startup authorization listener and immediately enters the loader on
the same CAN connection. Follow the prompt before cycling ECU power. See the
[Windows pairing-file walkthrough](../readme-grab-key.md) for the full sequence.
A valid existing credential is required for this authorization step.

Read the 24 authentication bytes, saving progress after each verified byte:

```bat
bin\m749-cli.bat --read-pair ecu.pair --channel PCAN_USBBUS1
```

Repeat the same command to resume. Existing entries are checked against the
connected ECU before new bytes are added; a mismatch leaves the file unchanged.
New bytes are written through a flushed temporary file and atomic replacement.
An interrupted read retains the last completed checkpoint. `.pair` files are
local credentials and excluded from git by default. Progress prints indices
and counts, without printing the stored key values.

The UTF-8 file has a version/profile header followed by decimal-index/hex-byte
pairs. For example, this file knows only two bytes; all others are unknown:

```text
M749PAIR1 I865
0=00
23=FF
```

| Decimal indices | Contents | ECU addresses |
| --- | --- | --- |
| 0..15 | Paired key | 0x08274000..0x0827400F |
| 16..23 | I865 reference | 0x0804C2B4..0x0804C2BB |

Omitted indices are unknown. Zero and FF are ordinary known byte values.
Blank lines and `#` comments are allowed; duplicates, invalid bytes, unsupported
headers and out-of-range indices are rejected. A complete file is required for
authentication, including during an upload dry run:

```bat
bin\m749-cli.bat --upload rusefi.hex --channel PCAN_USBBUS1 --pair-file ecu.pair
```

`--pair-file` and `--immo-backup` are mutually exclusive. To convert the existing
validated full backup without CAN access:

```bat
bin\m749-cli.bat --export-pair ecu.pair --immo-backup "bin\Read_FULLFLASH_I865LB52_w2404b1____(240626_103727).bin"
```

Export fills missing entries in an existing compatible file and rejects
conflicting known bytes before saving. The full backup is unnecessary after
export. CAN reads still need loader access: they cannot obtain the missing key
to satisfy a locked application's initial authorization condition.

## Calibration

I865 calibration is a separate operation:

```sh
python3 bin/m749_image.py --calibration --format hex calibration.bin calibration.hex
bash bin/m749-cli.sh --upload calibration.hex --calibration --dry-run
bash bin/m749-cli.sh --upload calibration.hex --calibration --channel PCAN_USBBUS1
```

Calibration upload requires activation-capable software already installed.
Its retained software CRC is checked after boot. Software upload preserves
calibration and checks its retained CRC after boot. An invalid retained domain
prevents firmware activation; the CLI cannot calculate a remote CRC through the
loader's additive-checksum-only service before programming.

## Transaction and completion

This sequence describes rusEFI HEX/SREC updates. OEM BIN completion uses the
application-session check described under selected-file writes above.

1. Validate the entire input and optional pairing credential. If requested, complete
   normal IMMO authorization. Enter programming session 02, wait for the
   application handoff, and authenticate with the I865 loader polynomial.
2. Compare individual loader sentinel bytes and its stored CRC word. Check the
   activation ABI for a calibration update, read the retained domain's CRC
   trailer, and check space for the required loader metadata transaction.
   Before a software update, read and validate the MCU identity and RAM options.
   Accept a valid existing 384/448/512 KiB setting, or erased EOPB0=FFFF with
   access=5AA5 for first-boot RAM setup. Unsupported MCU IDs, insufficient
   non-erased options, protected erased options and failed reads stop before
   erase, download, metadata writes or activation reset. Software
   `--check-target` uses the same checks. OEM BIN restoration and
   calibration-only updates skip this RAM check.

   **The loader cannot verify SLIB before application erase.** FF01 reads
   individual bytes. The [AT32F435/437 reference manual, section 5.6](https://www.arterychip.com/download/RM/RM_AT32F435_437_EN_V2.06.pdf#page=111)
   requires 32-bit accesses to flash registers, including SLIB_STS0 at
   0x40023CCC. First-boot firmware checks SLIB with a word read before
   programming erased EOPB0. If SLIB blocks setup, the new application
   returns to the loader with boot reason 19 and leaves EOPB0 unchanged.
3. Erase only the chosen domain, in 4 KiB requests. Software uses two disjoint
   ranges, preserving the calibration gap. Download each range with 34/36/37,
   honoring negotiated block length and starting the counter at zero.
4. Verify every range using FF01 block sums. `--verify-bytes` adds exact
   individual-byte comparisons instead; it is substantially slower. Block sums
   alone are not CRCs or proof of byte equality.
5. Complete the minimal six-DID loader metadata handshake and verify those
   records, then request reset. The OEM loader writes the SRAM return token.
6. Before actuator initialization, the new application checks the software,
   calibration and supported loader CRCs. It preserves the validity page's
   remaining bytes and writes the normal marker last. Failure resets into the
   resident loader without starting engine control.
7. Read application activation status, both CRCs and the persistent marker.
   Reset again with a cleared SRAM token, then recheck. Only this complete
   sequence prints `Upload complete` and returns exit code 0.

Errors return 1, usage errors 2. A failed write/erase/verification is not retried
and does not trigger a cleanup reset. An interrupted update can leave incomplete
software in flash; retry requires another complete, validated image. A successful
dry run returns 0 but does not claim device compatibility or flashing success.

## Programming-session rejection

`Stopped while entering programming session: UDS 10 rejected: NRC 22`
means the ECU rejected `10 02` because entry conditions were not met. This
happens before loader authentication, erase, download or activation. That
attempt sent no flash erase or programming request; it does not establish the
state left by any earlier attempt. The CLI stops without trying to bypass the
condition or sending a recovery reset.

Confirm the installed firmware using identification only:

```bat
bin\m749-cli.bat PCAN_USBBUS1
```

Both OEM and rusEFI identification use read-only DID queries. Bare/positional
identification and `--identify` use the same transport defaults and do not enter
an OEM session or authenticate.
It sends no flash erase/download requests. Capture its output, particularly
session/authentication results and DID F189. NRC 22 alone does not identify a
specific unmet condition. The replacement firmware checks that the engine is
stopped; the OEM application has separate admission checks, so do not infer
an engine-running diagnosis from that code alone on an OEM bench ECU.

On the restored I865 bench, session 03 and its seed/key authentication succeeded
while an immobilizer-related programming-entry condition remained unsatisfied.
Diagnostic authentication does not satisfy that separate condition.
The normal OEM authorization exchange is now recovered and validated live;
use `--pair-file` or `--immo-backup` above for this paired bench. The CLI
does not automatically retry a rejected session or change admission state via
a debug probe.

## Minimal metadata handshake; history management TODO

History is not required for transferring bytes. In this loader, however, the
six-DID write transaction (F188, F189, F194, F195, F198, F199) arms the
return-to-application path used by reset 11 01. Reset alone after an erase stays
in the loader. These programming records are distinct from ECU identity/VIN.

The CLI retains existing programming-record bytes and appends them through the
OEM service. If the history is empty, as in the supplied full I865 image, it
creates a record identifying `fw-m74.9 CLI`, the software CRC and today's UTC
date. This initializes programming metadata; it does not infer an OEM build date
or alter the ECU identity records.

The loader appends 256-byte records in 0x0824E000-0x0824EFFF, without erasing
that page. Before any application erase, the CLI requires the next loader-selected
slot to be fully FF and refuses a full/partially written journal. Full-page
compaction, history browsing/export and a metadata-free activation route remain
TODOs. The uploader does not erase protected NVM to make space.

The payload whitelist still excludes every loader/metadata/NVM region. The only
additional writes are the resident loader's own programming-state/history
transactions and the application's narrow, CRC-gated validity-page transaction.

## Power interruption and recovery

This updater is not yet validated for power-loss recovery. It updates the sole
application in place; there is no second image or automatic rollback.

Before the first application erase, the OEM loader changes the persistent
marker to programming state. During erase/download/verification, the intended
recovery path is to remain in the preserved OEM loader and retry the complete
image over CAN. Firmware transfers do not resume at the last completed block.
This is the expected protocol behavior, not a successful hardware power-cut test.

Interruption during programming-record writes can leave metadata that the CLI
refuses to reuse. During final activation, the application erases and restores
a 4 KiB marker page using a RAM copy, then writes the normal marker last.
Loss of power during this operation can lose the saved page or leave a partial
marker. Automatic CAN recovery is not established for those states; J-Link
recovery may be necessary. The upload payload excludes the OEM loader, but that
alone does not prove that every power-cut state is recoverable over CAN.

The bench has demonstrated J-Link OEM restoration following a firmware startup
failure. That is separate from power-cut validation. Recovery testing must
cover application erase, transfer, metadata and marker publication before this
can be described as safe for unattended field updates.

## Validation and limits

The Java M749 suite covers image preflight, ISO-TP, checksum byte
reads, protected ranges, metadata capacity, activation status, IMMO authentication, rejection,
timeouts and pair-file persistence/resume. A live Windows PCAN byte read
returned 01 at 0x08000004 after loader authorization. Offline export recovered
all 24 expected bytes, and Windows upload preflight accepted the compact file
with software CRC 59F9BC66. Live CAN capture saved all 24 bytes to ecu-can.pair;
a second pass verified every saved byte. All captured bytes match the original
backup. Interrupted-read resume has unit coverage; the live second pass used
a complete file. Memory-contract and activation checks also pass. The first hardware transfer matches the complete input image
byte-for-byte, and the normal boot marker is set. The original readiness check failed
after a scheduler-priority startup error. The corrected D30E5B07 image now
reports readiness, both expected CRCs and the normal marker after a bench
power cycle; its loader regions match the original backup. The full corrected
upload transaction was not observed here. Interrupted-power recovery remains
unvalidated.

OpenBLT replacement and generic AT32 MFS layouts are incompatible with this
resident-loader contract. The local narrow bank-2 driver follows the register
sequence in [Artery's SDK](https://github.com/ArteryTek/AT32F435_437_Firmware_Library/blob/master/libraries/drivers/src/at32f435_437_flash.c)
and [AT32F435/437 reference manual](https://www.arterychip.com/download/RM/RM_AT32F435_437_V2.07_EN.pdf).

Bench follow-up: full-transfer PCAN flow control and flash timing, physical cold
boot, interrupted-power recovery, and preservation of protected ECU data. Offline tests cannot establish those hardware properties.

### Startup and adapter failure diagnostics

After a failed upload, the console disables Flash until **Scan / query again**
obtains a fresh identity. Clicking Flash cannot repeat an operation using the
identity from before a failed transfer.

The uploader keeps the full 60-attempt F1A0 startup wait. If it expires, one
bounded F186 read distinguishes programming session 02, another session,
a rejected query, malformed replies, transport failure and no response.
F186=02 confirms the diagnostic session; it does not identify why startup failed.
No recovery reset or programming replay is sent.

New firmware publishes a 64-byte boot diagnostic record before normal runtime
initialization. On session-02 failure, the uploader authenticates, rechecks the
same loader profile and reads only this fixed record, with a 15-second budget.
This diagnostic uses byte comparisons with wrong-candidate controls. Its
version, checksum, software CRC and boot sequence protect against malformed,
torn, wrong-image and unchanged pre-reset records. If no sequence baseline is
available, the output explicitly says that freshness is unverified. Older
firmware may have no record. The record is volatile; capture the log before
removing ECU power. Failure to read it does not replace the original readiness
error and does not authorize erasing or changing options.

The diagnostic distinguishes MCU mismatch, insufficient/non-erased RAM options,
access protection, SLIB restrictions, image checks, marker/token admission,
option-controller failures and later activation failure. Stage-only records
report the last completed stage, not a guessed fault. Existing protection,
image checks and option-write restrictions remain in force.

`--block-size` and `--stmin` describe host **receive** flow control. Outgoing
firmware data follows the ECU's flow control. Optional `--tx-gap 0..127` adds a
minimum outgoing consecutive-frame delay in milliseconds; the Java CLI and UI
default to 1 ms. Use `--tx-gap 0` to explicitly disable the host minimum. The effective delay is the larger of this setting and the
ECU-requested STmin. Overall deadlines still apply; pacing never enables a
request replay. Use this as a diagnostic setting, not proof that pacing fixes
an adapter fault.

UDS errors include the current SID/phase, latest ECU flow control and up to 16
recent frame metadata entries. Adapter BELL also logs bounded recent metadata.
Firmware contents, security keys and pairing payloads are omitted. The pending
UDS block address does not identify the exact CAN frame rejected by an adapter.

## USD RAM-option maintenance

The console's **USD maintenance** action and the CLI's `--inspect-usd`,
`--patch-usd` and `--verify-usd-patch` commands provide separate I835 and I862 option
inspection, explicit apply and verification. Apply requires a complete saved
inspection and `--confirm-usd-erase`; `--dry-run` validates inputs offline.
This operation is not performed by normal firmware upload. See the
[USD maintenance guide](usd-patcher.md) for the exact target restrictions,
commands, unconfirmed-result handling and hardware qualification limits.
