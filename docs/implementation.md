# OmegaTerm 1.0 implementation notes

## Transport selection

The assembler includes a single C64 transport per PRG. The [serial implementation](serial.md) uses the same command dispatcher, directory, screen modes, file handling and SID frame decoder. The UCI packet buffer, fast text bursts and Mahoney player are specific to the native Ultimate binary. The following network and identification details describe that binary.

## From the dialer to the socket

The C64 accepts a hostname or IPv4 address with an optional decimal port. The dialer in `source/dialer.asm` trims spaces, recognizes optional ATD, ATDT and ATDP prefixes and builds a lowercase, NUL-terminated ASCII hostname. The port defaults to 6400. Redial stores the cleaned address.

For example, `ATD192.168.1.50:6400` and `192.168.1.50:6400` both produce the command bytes `03 07 00 19` followed by the ASCII string `192.168.1.50` and a zero byte. When the prefix precedes a DNS name, it needs a separating space. This keeps names such as `ATD-BBS.EXAMPLE` intact.

`source/uci.asm` handles the Ultimate Command Interface and network target 3. Only the foreground loop touches the command, data and status queues. Video and audio interrupts never issue UCI commands.

| Register | Read | Write |
|---|---|---|
| `$DF1C` | State and availability flags | PUSH, DATA_ACC, ABORT, CLR_ERR |
| `$DF1D` | Device ID `$C9` | Command byte |
| `$DF1E` | Data FIFO | Unused |
| `$DF1F` | Status FIFO | Unused |

| Operation | Opcode after target `$03` | Remaining command bytes |
|---|---|---|
| TCP connect | `$07` | Little-endian port, NUL-terminated ASCII host |
| Read | `$10` | Handle, little-endian length |
| Write | `$11` | Handle, raw bytes with no added terminator |
| Close | `$09` | Handle |

Socket handle zero is valid. The driver confirms the idle state before pushing a command. For a single-part response it confirms Data Last before reading the two status digits. As in the supplied UltimateTerm sample, a read requests up to 892 payload bytes. This leaves room for the two-byte length in the 896-byte FIFO. If the cartridge signals Data More, a separate loop reads the total count from the first part, accepts each drained part and checks the status on the last part. This never issues a second socket read for the same data.

The driver rechecks missing availability flags on `$DF1C` for a bounded interval. A FIFO read consumes a byte, so the code never retries a read of `$DF1E` or `$DF1F` to check the previous result. It checks socket error suffixes on empty reads and uses DATA_ACC to discard any remaining status text. After three empty reads, the idle loop adds a keyboard-aware pause of up to about four milliseconds between polls. Receiving data clears the counter. This pause is outside the block, command parameter and audio paths.

| Read result | Handling |
|---|---|
| Status `00` and a positive length within the request | Consume the indicated number of bytes |
| Status `02` with count `$FFFF`, zero or absent, and no payload | Keep polling unless the error suffix is 9, 104 or 107. The usual idle response is `$FFFF` with errno 11 |
| Status `01` or a successful read of zero bytes | The remote host closed the connection |
| Invalid counts or incomplete replies | Stop the session and return to the menu |

Writes preserve embedded zero bytes. A partial write resumes at the first unsent byte. An explicit zero progress count allows another attempt under the same deadline. A missing or ambiguous byte count never causes a blind retransmission. The driver accepts status-only replies from older firmware and rejects inconsistent byte counts. CIA2 timer B guards blocking commands and incomplete transfers. The user can leave an idle terminal connected indefinitely.

## Directory and disk layout

`source/directory.asm` draws the menu in standard C64 text. Each group starts on a page boundary. An index is five times the zero-based page plus the zero-based key position. Every record spans 64 bytes. See the [directory format](../directory/README.md). Search scans the two zero-terminated fields with wraparound. Only a dial key or an explicit connect or redial operation opens a socket.

`tools/catalog.py` converts the CSV into 10,240 bytes in memory. `tools/disk.py` writes them as `OMEGA.BOOK` inside the D64, then checks the PRG and SEQ file types, order and contents. The separate PRG target needs only ACME and Make. At startup the loader relocates the directory code to `$7500` and clears the 160 slots. The only initial IEC traffic is the existing drive probe.

F7 opens `OMEGA.BOOK,S,R` on logical file 2, secondary address 2. `source/book_disk.asm` stages the incoming bytes in `$8800–$8FFF` and `$A000–$BFFF` while the wide screen is idle. It checks field endings and character ranges, requires EOI exactly on byte 10,240 and validates populated addresses through the dialer parser. Only then does it replace the active book. The routine closes the channel on success or error. A RAM download taking over bank 2 disables the staging path.

`directoryReleased` is zero while the menu can use the book. A transfer into `$4D00–$7FFF` sets it to 1. Returning to BASIC sets it to `$40`. Both states leave manual connection and redial available. The last address lives in the saved menu image under I/O.

## Private PAL picture command

The [$93 extension](turbo56k.md#omegaterm-mucsufli-extension) keeps the original terminal ID. The resident guard in `source/muc_guard.asm` validates the header and consumes rejected packets by length. A RAM transfer overlapping the viewer disables its capability flags. The two display fields share RAM with the terminal, the offline directory and the temporary wide display. `source/muc.asm` uses page and fragment swaps so UCI remains usable while bytes arrive. The 6510 raster routine takes over only after the whole image arrives. CIA1 timer B aligns the raster while CIA2 timer B stays assigned to the network.

Each display line forces a late bad line, so the VIC-II reads `$FF` as the colours of screen columns 0 to 2 and shows them light grey. `muSpriteByte` notes whether the first sprite carries any dots. If not, `muCover` fills it with solid data from screen row 3 to 198, `muPrepare` paints the strips black, and `muNext` moves that sprite to X 0 in front of the bitmap as one plain black colour. The number of active sprites and every timed instruction stay the same. Fifteen entries of `muOffs` keep the swapped terminal bytes clear of the extra sprite rows.

Before reception overwrites the directory, `source/book_swap.asm` sets `directoryReleased` to 2 and preserves the menu code and file reader in 24-byte gaps between VIC-II fetches and the terminal backup. The same exchange restores the code on a normal exit, a local escape or an interrupted read. The records are cleared. F7 can now load another list. The drive number and last address survive. The disk file supplies only records.

## Local escape and recovery

`source/escape.asm` checks the CIA1 keyboard matrix for Commodore and F1 independently. The selected rows must report PA7/PB5 and PA0/PB4 respectively, with the opposite PB bit released. This prevents a joystick fire signal from substituting for F1. The routine restores the original port selection and processor state on normal return. A buffered `$89` in the running terminal also requires the Commodore modifier because SHIFT+F1 produces the same PETSCII code.

Checks run in the command wait loops, before socket reads, in the terminal loop, at the disk prompt and during PCM and SID playback. The ordinary IRQ keyboard scan can be disabled during a transfer. The matrix check still works. On escape OmegaTerm unwinds to the saved stack pointer, aborts a pending operation if necessary, makes a bounded attempt to close a known handle, restores RAM and hardware state, and returns to the dialer. A failed close cannot re-enter the error handler or overwrite the original diagnostic. A permanently unresponsive cartridge may still need a reset before a new connection is possible.

OmegaTerm drains rejected blocks only where the declared length gives a boundary. It never searches binary payloads for a command marker. An invalid memory destination skips the block without a write. An oversized disk block cancels the file transfer. A bad SID register table restores the standard order. A bad SID frame is skipped while preserving synchronization. The dialer reports the last such warning after disconnect. A lost or ambiguous TCP payload can no longer be decoded safely, so the session ends with the operation and failed check shown in the [diagnostic table](../README.md#reading-a-uci-diagnostic).

## Text and transfers

- PETSCII, commands, parameters, file data and audio share a receive buffer. Parameters can cross any number of read boundaries. Binary blocks preserve `$00`, `$FE` and `$FF`.
- The serial version's three-character limit per interrupt is gone. `source/fast_text.asm` writes up to 16 printable characters at a time. The PETSCII renderer handles controls, line endings and scrolling. In split-screen mode it also handles ordinary characters to keep raster interrupt latency low.
- For `$82`, `source/block.asm` consumes any buffered part of the block, then requests only the bytes still needed. The remaining bytes go straight from the FIFO to the destination. For single-part replies of at least 96 bytes, the driver prepares 16 indexed stores and reuses them across successive pages. Programs starting at `$0801` update the BASIC end pointer only after the whole transfer arrives.
- Each nonempty memory block must fit entirely inside `$0400–$BFFF` or `$D800–$DBFF`. A zero-length block writes nothing. The driver rejects blocks that overlap terminal code or I/O registers.
- Disk transfer `$86` accepts up to 256 bytes per block. It uses CRC-16 and the RetroBBS acknowledgement, retry and cancellation codes. The user can choose the drive and accept or decline the file.

## Wide display implementation

A fresh load relocates the fonts and optional renderer into VIC bank 2. The native Ultimate program loads only the mixed-case font and makes the other, at `$7C00`. `columns` in resident memory is zero for the standard terminal, `$80` for the wide terminal and `$40` after the workspace has been released. Only bit 7 enables the extra code. The loader, menu, TCP driver and existing 40-column display remain available when this code is gone.

The screen and bitmap in banks 0 and 2 have identical relative offsets. A picture uses bank 0 and the wide display uses bank 2. The CIA2 bank switch preserves the unrelated port bits. During wide drawing the processor can read RAM under BASIC by writing `$36` to `$01`. KERNAL and I/O remain visible. In split mode the first raster handler selects the upper bitmap in bank 0, and the second switches to high-resolution bank 2 for the lower rows. The status of the connection and the TCP transport are independent of this switch.

Both column modes use the same vertical scroll in the bitmap and text areas. The terminal reads both bytes of a split command before updating the display settings. The upper IRQ latches the split row for the current frame. The lower IRQ starts three raster lines before the last bitmap line and waits for that line before switching the VIC registers. This keeps small changes in interrupt latency from moving the join between picture and text. During a split, UCI receives long replies through the interruptible byte loop. Serial clients defer polling near the split while RTS is closed.

`source/wide.asm` maps each pair of 4×8 characters to one 8×8 tile. `wDraw` touches one nibble per scan line. The paired loop can paint two independent glyphs with one write per scan line. A short burst copies up to 15 more screen codes from the existing RX packet, stopping before a control byte or the last column. IRQs resume before the bitmap is updated. The single-cell path handles isolated bytes and split screens. The cursor inverts the selected half-cell temporarily. The 2,000 screen codes allow character-set changes, insert and delete without reading back shapes.

The scroller moves pixels, text and colors in eleven parallel 40-byte strips. It picks a safe row order for the direction and moves each retained row once even for a multi-line command. Window boundaries are inclusive on the wire and exclusive at the bottom internally. A distance at least as large as the window clears just that window. The matrix shortcut is checked during scrolling and long redraws.

For a validated memory block overlapping bank 2, or the font before it, `reserveBlock` restores the standard screen before any payload write, then disables all calls to the optional code. The same lockout applies after exiting to BASIC. Reloading the complete PRG restores the fonts and executable code. An invalid or empty transfer never retires the module. Color RAM, bitmap transfers at `$2000`, disk buffers and audio queues remain independent of it.

## Identification and audio

| Turbo56K query | Reply |
|---|---|
| `$A2` | One 24-byte write with the 22-byte space-padded ID `RTOMEGATERM 1.0 UCI` and version bytes `00 08` |
| `$A4 01` | `02 28 19` for 40×25 or `02 50 19` for 80×25 |
| `$A4 02` | `01 00` reports a network connection |
| `$A3 93` | `04` when the viewer is available, otherwise `80` |
| `$A4 05` | `01 80` with the picture extension, otherwise `01 00` |
| `$A4 06` | `02 00 11` reports one SID and 4-bit mono PCM in the fixed 11 kHz rate class |

The C64 identifier lets RetroBBS select PET64. The terminal accepts the speech output command for compatibility and discards speech data until the stream switches back to the screen.

**PCM playback (`$83`).** Each incoming byte yields two samples, low nibble first. Eight pages of RAM form a ring buffer. The CIA1 timer A interrupt consumes one sample every 89 cycles on PAL and every 93 cycles on NTSC. Playback starts after three full pages, or sooner if the end marker arrives. A slow or stalled network can still cause audible gaps.

**Mahoney playback at 16 kHz (`$87`).** The CIA1 timer A interrupt writes one setting to the volume register of the SID every 62 cycles on PAL and 64 on NTSC, while the ordinary receive code fills the queue.

**Mahoney playback at 31 kHz (`$89`).** An interrupt cannot do this: with 32 cycles per sample there is no time left, and it comes late whenever the receive code is in the middle of an instruction. `source/sid_hifi.asm` has no interrupt. Every path through it writes `$D418` once every 32 cycles, including the socket reads, the answers and the keyboard. Playing a sample takes 22 cycles, so each of them leaves 10 to do something else. The copy loop takes two bytes from the FIFO for each sample, which is why the two halves of a record arrive interleaved. Copying needs half of the time, and the rest is for the Ultimate to get the data ready. The queue has twelve pages and starts to play with five records in it. The sound waits only when the queue is empty, when the network splits a pair of bytes, or when an older firmware has not released the last command yet.

The player takes the place of the second 80-column font. `wideFont` makes that font again at `$7C00` from the first one, each time the 80 columns start. A program from the BBS that overwrites either of them retires the player too, and the terminal answers `$89` with a zero.

**The web terminal** has all three commands. For `$87` and `$88` it asks for PAL and 8580, and converts the settings to the midpoints of their input intervals. For `$89` it asks for plain samples. It converts the stream to the rate of the sound card without a break between the records, paces its answers by the sound waiting in Web Audio and consumes the outstanding records on cancellation. See the [stream format](turbo56k.md#omegaterm-mahoney-extension).

**Stopping C64 audio.** X and Space are read from the keyboard matrix. A Mahoney stop first silences the player: `$87` disables CIA1 timer A, `$89` turns its writes to the SID into reads. The client then sends one cancellation byte, drains outstanding records through the final marker, acknowledges completion and continues parsing the same connection.

**SID playback (`$84`).** The player updates the SID at raster line 100 once per video frame. The low raster byte takes that value only once per frame on both PAL and NTSC. The first synchronization reply is sent at frame 50, then every 100 frames. Command `$85` supplies 25 register indices.

## Memory map

| Region | Purpose |
|---|---|
| `$02C0–$02E6` | UCI-only command scratch, above SID data and drive filename |
| `$0400–$07FF` | Text screen, sprite pointers and temporary disk buffer during a save |
| `$0801` | BASIC loader and start address for received BASIC programs |
| `$0900–$0EFF` | CRC tables and temporary disk save code |
| `$0B00` | Start of the offline menu overlay. Its previous contents are saved and restored |
| `$1000–$1FFF` | PAL raster code, picture decoder and lookup tables |
| `$2000–$3FFF` | Bitmap |
| `$4000–$4CFF` | Flood-fill workspace, 3328 bytes |
| `$4D00–$74FF` | 160 directory records |
| `$7500–$7BFF` | Offline directory, search and file reader |
| `$7C00–$7FFF` | Wide uppercase and graphics font, made by `wideFont` |
| `$8000–$83FF` | Wide mixed-case font |
| `$8400–$87E7` | Wide screen attributes, one byte per adjacent pair |
| `$8800–$8FCF` | Wide character codes, 80 per row |
| `$9000–$93FF` | Mahoney 31 kHz player |
| `$9400–$9FFF` | Optional renderer and display command handlers |
| `$A000–$BF3F` | Wide bitmap under BASIC ROM |
| `$C000–$CFFF` | Entry point at SYS 49152, session management, parser, transport and text |
| RAM under `$D000–$DFFF` | Overlay images and last address |
| `$E000–$F2FF` | Audio, graphics, block transfers and support routines |
| `$F300–$FEFF` | Mahoney 31 kHz queue (includes the receive buffer and the text lookup page, rebuilt after audio) |
| `$F300–$FBFF` | Mahoney 16 kHz queue |
| `$F400–$FBFF` | PCM queue or temporary backup of low RAM while the menu or disk overlay is active |
| `$FC00–$FF7B` | Receive buffer |
| `$FF80–$FFF9` | Resident picture command guard |
| `$FFFA–$FFFF` | Interrupt vectors in RAM |

`.obj/omegaterm.sym` lists the actual addresses for this build. Assembly-time checks prevent sections, buffers and vectors from overlapping.

## Verification

`tests/machine.py` models the cartridge and C64 memory. `tests/test_uci.py` runs the assembled loader, checks the English menu and error 84 prompt, exercises the directory and redial logic, and tests both short and coalesced reads. It covers keyboard input, query responses, graphics, transfers up to 40,000 bytes, CRC retries, PCM, SID and error recovery. `tests/test_recovery.py` injects gaps in the availability flags, multipart replies, alternative empty replies, malformed blocks, write stalls and a non-responsive command interface. It checks the shortcut during dialing, text, incomplete parameters, disk I/O, audio and stalled operations. `tests/test_tcp.py` connects the same machine code to the benchmark server over local TCP and checks text cursor replies, bitmap contents and the on-screen report.

`tests/test_wide.py` checks mode selection and redial, edge wrapping, cursor visibility, character sets, editing, windows, bidirectional scrolling, a one-row window, mixed graphics and text, disk and audio return, memory reuse and local escape. It reconstructs the expected bitmap from the character codes and tests all 8,000 bytes. The TCP tests drive the width diagnostic in both modes and verify a 16,000-byte picture transfer while wide text remains on screen.

`tests/test_directory.py` checks the PRG and SEQ files independently against the standalone build and CSV. It feeds every populated record to the 6510 address parser and checks paging, search, temporary edits, file access and safe reuse of directory memory. The test bus rejects accesses to common SwiftLink addresses. It models only the hardware behavior the suite uses. It omits electrical bus behavior, exact VIC-II bus contention and the cartridge's actual firmware. Raster splits, PAL/NTSC timing, disk I/O, audio and live RetroBBS interaction still need physical testing. The original intermittent disconnect on Ultimate II+ firmware 3.15 (125) has no confirmed hardware diagnosis.

`tests/test_sid_hifi.py` plays 31 kHz streams through the assembled player and measures every interval between two writes to the SID. It covers partial and odd replies, slow and older firmware, a stalled network, the stop keys at every stage, a closed connection and the refusal. Real firmware and the sound itself still need listening.

`tests/test_muc.py` uses synthetic, fragmented images to check both fields, the keyboard, return to the terminal, interrupted reception and subsequent F7 reload. It skips VIC-II raster timing. The PAL viewer has also been checked separately in VICE x64sc with the REU disabled. Physical hardware and live Ultimate firmware remain unverified.

For a first hardware check, run the [text stability test](../README.md#test-intermittent-text-disconnects-on-your-lan) and the [LAN speed test](../README.md#measure-transfer-speed-on-your-lan). Then connect to RetroBBS, verify PET64 identification, display a multicolor picture, transfer a file and try audio playback. If a problem occurs, record the hardware model, firmware version, video standard, operation and exact UCI message.

## References

- The supplied `ultimateii-dos-lib` files include `docs/command interface.docx`, `src/lib/ultimate_lib.c` and `src/samples/ultimateterm.c`.
- The [Ultimate command interface register reference](https://1541u-documentation.readthedocs.io/en/latest/uci/core_uci_architecture.html) describes DATA_ACC, state transitions and ABORT. The [C64 keyboard matrix](https://www.c64-wiki.com/wiki/Keyboard) lists the CIA1 rows and columns.
- Gideon's Logic documents the [UCI network target](https://github.com/GideonZ/1541ultimate/blob/master/doc/uci_network_target_v1.0.pdf) and [empty read behavior](https://github.com/GideonZ/1541ultimate/blob/master/doc/uci_network_target_read.md).
- RetroBBS implements [client queries](https://github.com/retrocomputacion/retrobbs/blob/master/common/connection.py), [terminal identification](https://github.com/retrocomputacion/retrobbs/blob/master/retrobbs.py) and [audio streaming](https://github.com/retrocomputacion/retrobbs/blob/master/common/audio.py).
