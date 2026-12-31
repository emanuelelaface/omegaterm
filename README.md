# OmegaTerm 1.0.3

**A Commodore 64 terminal for Ultimate, Turbo232, SwiftLink and the User Port by [emanuelelaface](https://github.com/emanuelelaface).**

The four C64 programs share the OmegaTerm dialer, PETSCII, Turbo56K 0.8, 40- and 80-column text, pictures, disk downloads and SID/PCM audio. Choose the program for your hardware. Ultimate uses the native Command Interface (UCI) with SwiftLink emulation off.

[**Download OmegaTerm for Windows x64, Mac Apple silicon or Mac Intel**](https://github.com/emanuelelaface/omegaterm/releases/latest) · [**Desktop guide and Linux instructions**](desktop/README.md)

[**C64 disk with all four programs**](build/omegaterm.d64) · [**Directory format**](directory/README.md) · [**MIT license**](LICENSE)

## Choose a C64 program

| Hardware | Program on the D64 | Standalone file | Link |
|---|---|---|---|
| Ultimate, native UCI | `OMEGATERM` | [omegaterm.prg](build/omegaterm.prg) | TCP/IP |
| Turbo232 cartridge | `OMEGATERM-232` | [omegaterm-232.prg](build/omegaterm-232.prg) | 57,600 bps |
| SwiftLink cartridge | `OMEGATERM-SL` | [omegaterm-sl.prg](build/omegaterm-sl.prg) | 38,400 bps |
| C64 User Port modem | `OMEGATERM-UP` | [omegaterm-up.prg](build/omegaterm-up.prg) | 57,600 bps |

Load a program by its full name. For example, on a C64 with SwiftLink use

```basic
LOAD"OMEGATERM-SL",8,1
RUN
```

## Serial modem quick start

1. Set the modem to the speed in the table, **8N1 with RTS/CTS**. For User Port use a compatible high-speed Wi-Fi modem and turn UP9600 off. On Turbo232 or SwiftLink, press **B** until the displayed base matches the cartridge. The default is `$DE00`.
2. **F5** opens the terminal without sending any command. Use it for AT commands and direct connections. For a Zimodem that still starts at 300, 1200 or 2400 bps, select its current rate with **R** and press **I** once to send the initialization string and enter the terminal.
3. **F1** dials a host and optional port. **F7** loads the directory from disk, then **1–5** dial an entry. **RETURN** redials the last address. Use **INST/DEL** when RetroBBS asks for Backspace.
4. **Commodore+F1** returns to the menu. Whether this also ends the remote call depends on modem wiring and DTR settings. Read the [serial guide](docs/serial.md) for initialization, timing controls and troubleshooting.

## Radio and podcasts

With the RetroBBS SID04 update, the native Ultimate client and [OmegaTerm Desktop 1.0.3](desktop/README.md#mahoney-audio) advertise **Mahoney 22 kHz** at login. It uses the C64's own SID; the Ultimate is used only for TCP/IP, without REU or cartridge audio. The actual sample rates are 21,894 Hz (PAL, 45 cycles) and 22,233 Hz (NTSC, 46 cycles). The legacy **Mahoney 16 kHz** profile remains available with SID03 servers and older Mahoney-capable clients. Desktop uses the PAL rate and decodes the data in software. Choose a station or episode and press **Play**. On the C64, press **X** or **Space** to stop. Desktop uses **Space**. Other boards can still use the standard Turbo56K 4-bit PCM player.

The 22 kHz profile has been tested with the assembled 6510 code and a simulated UCI; real-hardware listening is not yet verified. It requires a continuous supply of large UCI reads. Sustained small replies or slow network/firmware may cause pauses; the queue never deliberately plays unpublished samples. Set the server environment variable `OMEGA_SID_MAX_HZ=16000` before restarting RetroBBS if needed. No menu changes are required.

The serial clients use standard Turbo56K PCM. SwiftLink carries up to 7,680 four-bit samples/s. Turbo232 and User Port carry up to 11,520. The live Mahoney extension carries one whole byte per sample and needs a faster link.

## First connection with Ultimate

1. Enable **Command Interface** on the Ultimate and confirm it has an IP address and working DNS.
2. Run `omegaterm.prg` directly, or mount `omegaterm.d64` on drive 8 and use the BASIC commands below.
3. For the BBS list, leave the D64 mounted and press **F7**. Press **1** on the first page to call Omega 64 BBS, or **S** to search. To dial manually, press **F1**, type a host or IP address with an optional port, then press **RETURN**. The default port is 6400.
4. If RetroBBS asks for BACKSPACE, press **INST/DEL** without SHIFT.
5. Hold **Commodore+F1** to hang up and return to the menu, even during a stalled socket read. Press **RETURN** to redial.

```basic
LOAD"OMEGATERM",8,1
RUN
```

Use a raw TCP port for PETSCII and Turbo56K. OmegaTerm treats `$FF` as a command marker. It does not negotiate Telnet, escape IAC bytes, render ANSI, or provide TLS encryption.

## Load the BBS directory from disk

The C64 starts with 160 empty slots. **F1** works without a disk. For the program and the BBS list, the [D64](build/omegaterm.d64) is all you need. All four programs share a single **OMEGA.BOOK** sequential file on that disk. Press **F7** in the local menu whenever you want to load or reload the list. Use **D** to select a drive from 8 through 15.

The disk directory fills 32 pages with [116 destinations](directory/boards.csv) from [C64 BBS List](https://www.c64bbslist.com/) and [SolidState](https://solidstate.com.ar/bbsstatus/). Separate groups keep RetroBBS, C64, other PETSCII systems, Amiga boards and reported connection issues easy to browse. An entry can be offline or require another terminal protocol. Check [sources and corrections](directory/README.md) for details.

| Key | From the menu |
|---|---|
| **F7** or **L** | Load OMEGA.BOOK from the selected drive |
| **D** | Select the next drive, wrapping from 15 to 8 |
| **1–5** | Dial the matching numbered entry on this page |
| **+ / −** or **cursor right / left** | Move one page, wrapping at either end |
| **SPACE** | Jump to the next group |
| **HOME** / **P** | Return to page 1 or jump to your personal pages |
| **S** / **N** | Search names and addresses, then highlight the next match in yellow |
| **F3**, then **1–5** | Replace the address and optionally change the name. An empty address clears the slot. RUN/STOP cancels editing |
| **C** | Toggle 40/80 columns before dialing |

**F3 edits are temporary.** They survive ordinary calls. F7 asks before replacing edited entries and checks the entire file before updating RAM. A failed read leaves the current list intact. To customize the disk permanently, edit [boards.csv](directory/boards.csv) and run `make disk`. The client reads the disk without writing to it.

**Memory downloads.** A transfer into `$4D00–$7FFF` releases the directory for the incoming program. A transfer into `$8000–$BFFF` releases the wide display and the scratch space for F7. Manual dialing and redial still work. Save or run the program before reloading OmegaTerm. Returning to BASIC releases both areas. `SYS 49152` alone restarts the manual dialer.

## MUCSUFLI gallery

OmegaTerm supports an experimental full-screen picture extension for compatible PET64 servers. Use **PAL at normal speed** on a C64 with the Ultimate Command Interface. The viewer fits in 64 KiB with the REU disabled. A compatible server supplies the image data. On NTSC the Side 4 plugin can offer Koala instead.

1. Open **Side 4 MUCSUFLI** on a server that provides the gallery. Select **1–4**. The C64 border changes from blue to light blue halfway through reception.
2. Use **SPACE** for the next image, **M** for Koala, **V** to cycle views and **Q** to return to the BBS. The PAL viewer alternates two 280×184 fields. Views A and B hold a single field to reduce flicker. The desktop client can blend both fields in software. The C64 viewer uses a black surround when the first sprite is free, as it is in images converted from JPEG or PNG by the RetroBBS plug-in. If a MUC uses that [sprite for picture detail](docs/turbo56k.md#omegaterm-mucsufli-extension), the viewer preserves the picture and its light frame.
3. Pictures reuse directory RAM, including temporary edits. Hang up with **Commodore+F1** when ready. Press **F7** in the local menu to bring the list back without restarting the client. **RETURN** still redials the last address.

The viewer pauses socket I/O while displaying a picture. The server can time out during a long pause. A memory transfer over `$1000–$1FFF` disables the viewer until the next PRG load. Run any downloaded program before opening a picture.

## Select 40 or 80 columns

Press **C** in the menu to change the width for the next connection. The menu and drive prompts stay in 40 columns. The width survives a hang-up and redial. A freshly loaded PRG starts at 40 columns.

**40×25** uses the C64 character generator. Choose it for traditional PETSCII art, raw screen dumps and fixed 40-column menus. **80×25** uses the 4×8 bitmap font from the display preview. It supports mixed case, uppercase and compact graphics, reverse video, ink and background colors, editing, text windows and scrolling. Two adjacent cells share one pair of colors. Graphics glyphs are approximations at this size. Drawing and scrolling cost more C64 CPU time than in standard text mode. Both widths use the same native UCI socket.

Select 80 columns directly in OmegaTerm. A BBS can query the selected width with Turbo56K `$A4 01`. OmegaTerm preserves the line breaks it receives, so a BBS that sends a line break after 40 characters will still use only half the width.

Turbo56K pictures use their original memory addresses. The terminal switches back to its wide display on the text command. The split-screen routine can show a picture above the wide text area. During disk transfers the drive prompt uses standard text and the wide page restarts when the transfer ends.

## Return to the menu from a stalled BBS

**Hold the Commodore key and press F1.** Keep both keys down briefly. OmegaTerm stops the session, attempts to close the socket and returns to the main menu. Press **RETURN** to dial the same address again. Redial opens a new connection. The BBS may ask you to sign in again.

The shortcut works during normal text, dialing, a stalled network command, transfers and audio playback. It is local to OmegaTerm. It also works while the BBS is silent or the C64 is waiting for the rest of a command. An interrupted download can leave a partial file. A drive operation already inside a KERNAL routine must return before OmegaTerm can check the keyboard.

OmegaTerm rechecks temporary missing UCI flags and recognizes more empty-read formats. It keeps the connection open when it can identify the next byte of the stream. If data is genuinely missing, the menu shows a short diagnostic code so you can report the exact failure.

## Address formats and redial

| Enter in the F1 prompt | OmegaTerm connects to |
|---|---|
| `192.168.1.50` | 192.168.1.50 on the default port 6400 |
| `192.168.1.50:6502` | 192.168.1.50 on port 6502 |
| `BBS.EXAMPLE:6400` | The named host on port 6400 |
| `ATD192.168.1.50:6400` | 192.168.1.50 on port 6400 |
| `ATD BBS.EXAMPLE:6400` | The named host on port 6400 |

OmegaTerm recognizes `ATD`, `ATDT` and `ATDP` in typed addresses. It removes the dialing prefix on the C64 before opening the TCP socket. Include a space after the prefix when using a hostname. This preserves DNS names that begin with `ATD`.

If you see **UCI ERROR 84 - HOST NOT FOUND**, press **F1** and try the numeric IPv4 address. Pressing **RETURN** at the menu repeats the last attempt.

## During a connection

| Key | Action |
|---|---|
| Commodore+F1 | Hang up and return to the menu |
| F8 (SHIFT+F7) | Disconnect and return to the menu |
| Commodore+M | Toggle typing sounds |
| SHIFT+RETURN | Send a line feed |
| RUN/STOP | Return to BASIC |
| X or SPACE during PCM, Mahoney or SID | Stop playback and return to the BBS |
| + / − at a disk prompt | Select a drive |
| Y / N at a disk prompt | Accept or decline the file |
| Hold F7 during disk transfer | Cancel at the next block |

### Leaving a session and running downloads

When the host closes the TCP connection, press **RETURN** for the menu or **RUN/STOP** for BASIC. After receiving a BASIC program into RAM, press **RUN/STOP** and type `RUN`. For machine language programs, follow the BBS instructions. Run the program before receiving pictures or drawings that could overwrite it.

## Verify the display over your LAN

Run this on a computer on your LAN, substituting its local IP address.

```sh
python3 tools/bench_server.py --bind 192.168.1.50 --port 6400 --columns
```

Select 80 columns on the C64 and dial that computer. The test queries the width, sends a full ruler, places an X in the final column and checks the cursor after wrapping. The report stays visible until a key is pressed or two minutes elapse. Restart the test for another connection. The test works in both widths.

## Test intermittent text disconnects on your LAN

Run the following command on a computer on your LAN. Replace the sample IP with that computer's IPv4 address. Then use **F1** on the C64 to connect to the same IP on port 6400.

```sh
python3 tools/bench_server.py --bind 192.168.1.50 --port 6400 --text-test 300
```

Leave the keyboard idle. The server sends 300 short lines, varies the pause between them and checks the cursor position after each line. This takes roughly three minutes. The test exercises idle polling and scrolling without loading a bitmap or program. Each line shows its sequence number. If it stops, note the last line number on the computer and the exact message on the C64.

The server prints its completed check count and closes the socket. In 80-column mode the close prompt replaces the text page. Press **RETURN** for the menu. To check the local shortcut separately, start another run and hold **C= + F1** during a pause. The server will report that the terminal closed the connection.

## Measure transfer speed on your LAN

The optional test server uses only the Python 3 standard library. Run it on a computer on your LAN. Replace the example address with **that computer's IPv4 address**.

```sh
python3 tools/bench_server.py --bind 192.168.1.50 --port 6400 --blocks 16
```

On the C64, press **F1**, enter the matching address and port, then press **RETURN**. Allow the computer to accept the TCP connection from the C64's network. The server handles one connection and exits. With no `--bind` option it listens only on localhost.

**The test overwrites 8,000 bytes of C64 memory starting at `$2000`.** Save any program or picture you need from that area first.

The server checks the terminal ID, Turbo56K version, connection type and support for command `$82`. By default, it sends 16 blocks of 8,000 bytes. Each block contains all 256 possible byte values. The timer stops when the terminal answers a query after the last block. Both screens show the payload speed in **bytes/s**.

The measurement includes TCP delivery, protocol processing and the final reply. It excludes text scrolling and disk writes. The server does not read the C64's RAM back for verification.

Native UCI bypasses the 38,400-baud SwiftLink limit. Actual throughput depends on the CPU, firmware, network, server and content. Throughput on a physical Ultimate II+ remains unmeasured.

## Troubleshooting

| Message or symptom | What to check |
|---|---|
| RELOAD FOR 80 | Reload the PRG after leaving BASIC or completing a large RAM download |
| ENABLE COMMAND INTERFACE ON ULTIMATE | Enable UCI and check for address conflicts. Reading `$DF1D` should return `$C9` |
| INVALID HOST OR PORT | Check the spelling and use a decimal port from 1 to 65535. Leave out the colon if you want the default port |
| UCI ERROR 84 - HOST NOT FOUND | Name resolution failed. Press F1 and try an IPv4 address |
| UCI ERROR 11 | Check the address, port and reachability of the BBS |
| UCI ERROR 02 | A read reported an invalid or disconnected socket. Reconnect |
| UCI TIMEOUT OR INCOMPLETE DATA | Check the network and firmware. A blocking operation with no progress for about 16 seconds ends the session |
| UCI R5 - TRUNCATED DATA | The cartridge delivered fewer bytes than the count announced. Record the code and press RETURN to reconnect |
| SKIPPED BAD BLOCK - M | A memory transfer targeted a protected area. A red border warns that the block was skipped. Do not run that download |
| SKIPPED BAD BLOCK - S | An invalid SID frame or register table was rejected |
| SKIPPED BAD BLOCK - D | A disk block exceeded 256 bytes. The local file may be incomplete |
| CHECK DRIVE OR OMEGA.BOOK | Verify the drive number, mounted disk, SEQ filename and [record format](directory/README.md). Press F7 to retry |
| PROGRAM IN RAM - RELOAD OMEGATERM | A RAM download owns the temporary file buffer. Save or run it first |
| RELOAD OMEGATERM FOR THE BBS DIRECTORY | Reload the PRG after leaving BASIC or receiving a program into the directory’s RAM |
| Garbled screen just after connecting | Check that the BBS port accepts raw TCP with PETSCII and Turbo56K |
| Delay on the first keystroke | Some firmware versions take tens of milliseconds to finish an empty read |

### Reading a UCI diagnostic

If an error recurs, note the **complete message**, the firmware and FPGA versions, and whether you were typing, waiting or receiving data. The letter identifies the operation. **O** means open, **R** means read and **W** means write. The number identifies the failed check.

| Code | Meaning |
|---|---|
| 1 | Unexpected UCI state |
| 2 | Missing status digits |
| 3 | Missing reply header or socket handle |
| 4 | Inconsistent byte count |
| 5 | Incomplete payload |
| 6 | Extra data or an overlong status |

These codes are generated by OmegaTerm. Messages beginning with **UCI ERROR** followed by two digits come from the cartridge. **RETURN** redials the last address. Use **F1** to change it.

## Build and test

Run `make` to build four C64 programs and the shared D64 in `build/`. Use `make serial` for the three modem programs or choose `make turbo232`, `make swiftlink` or `make userport`. The `make desktop` target creates the Windows and macOS ZIPs. The `make release` target builds all eight files. See the [desktop build instructions](desktop/README.md#run-or-build-from-source) for the extra tools.

To rebuild the native Ultimate PRG, use ACME 0.97 and GNU Make from the directory containing this README.

```sh
make clean
make ultimate-native
```

To rebuild the D64 or run tests, use Python 3.10 or later in a virtual environment. **Keep a separate copy of disks containing your own files.** The `make disk` command replaces the distribution image in `build/`.

```sh
python3 -m pip install -r requirements-dev.txt
make disk
make test
```

The tests run the assembled programs on a 6502 emulated by py65. Serial tests include a model of the ACIA data and status registers and a timed 8N1 link for the User Port. For the full suite, set `C64_ROM_DIR` to a directory with your own `basic-901226-01.bin` and `kernal-901227-03.bin`. The ROMs are excluded from this release. Without them the tests use simulated KERNAL calls and skip the ROM-dependent menu, keyboard and raster checks.

The test suite includes a TCP connection over localhost. Its models cover the UCI, IEC, CIA and VIC-II features used in the tests. Physical disk access, cartridge firmware behavior, audiovisual timing and a full RetroBBS session still need hardware verification.

See the [implementation notes](docs/implementation.md) and [Turbo56K protocol reference](docs/turbo56k.md).

## Credits and license

OmegaTerm is maintained by [emanuelelaface](https://github.com/emanuelelaface). It is based on [Retroterm](https://github.com/retrocomputacion/retroterm) by Jorge Castillo and Pablo Roldán. The upstream revision used for the initial UCI port is `0d5479b28126868fcc5ac716855790625d7c2b38`. The [MIT license](LICENSE) preserves their copyright notice and accompanies the PRG.

The three serial builds adapt the modem configuration, RTS gating and PCM playback techniques from Retroterm’s C64 source, `retroterm_univ.asm`. The Ultimate Command Interface specifications and the UltimateTerm example in `ultimateii-dos-lib` by Scott Hutter and Francesco Sblendorio informed the native transport. The C64 client is written in 6502 assembly. Thanks to Microtown BBS and SolidState for the [public directory sources](directory/README.md).

The PAL display timing and layout tables in `source/muc_raster.asm` and `source/muc_layout.asm` are adapted from the Algorithm / Algotech D2S2 slideshow, file 00. Credit for the original sequence and artwork belongs to the demo authors. The server plugin, demo disks and slide data are distributed separately.
