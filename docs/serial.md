# OmegaTerm serial clients for the Commodore 64

Each program runs independently. You can use a cartridge or a User Port modem without an Ultimate. The Ultimate program uses the native UCI network interface.

| Device | ACME define | Make target | D64 entry | Line speed | Four-bit PCM |
|---|---|---|---|---:|---:|
| Turbo232 | `SERIAL=232` | `make turbo232` | `OMEGATERM-232` | 57,600 bps | 11,520 Hz |
| SwiftLink | `SERIAL=38` | `make swiftlink` | `OMEGATERM-SL` | 38,400 bps | 7,680 Hz |
| User Port | `SERIAL=56` | `make userport` | `OMEGATERM-UP` | 57,600 bps | 11,520 Hz |

## Before the first call

The modem or serial bridge must support eight data bits, no parity, one stop bit and **hardware flow control**. The C64 requests individual characters by pulsing RTS. A bridge that keeps transmitting while RTS is released can lose bytes or corrupt a binary transfer. Choose a transparent binary connection to a PETSCII board.

For the cartridge builds, use **B** to cycle between `$DE00`, `$DF00` and `$D700` before opening the port. Use the actual hardware setting. OmegaTerm only addresses the selected page.

For the User Port build, use a Retroterm-compatible modem, for example a Zimodem wired for RTS/CTS. Turn **UP9600 off**. TX is PA2 and RX is PB0. PB1 drives RTS, PB2 drives DTR and PB6 reads CTS. The driver expects active-high handshaking at the CIA. Use the C64 at the normal PAL or NTSC clock.

## Directory and modem keys

| Key in the menu | Action |
|---|---|
| **F5** | Opens the link without dialing. Type AT commands directly or use a direct serial bridge. |
| **B** | Cycles the ACIA page on Turbo232 and SwiftLink. |
| **R** | Selects the modem's current speed for initialization only. The choices are 1200, 2400 and 300 bps. |
| **I** | Sends the Zimodem setup command at the selected initial speed and opens the full-speed terminal. |
| **<** and **>** | Shorten or lengthen the RTS pulse. The displayed value is a timing step. |
| **F1** | Dials an IPv4 address or host, with optional port. The default is 6400. |
| **F7** or **L** | Loads the shared directory from the mounted D64. Press **D** to select drive 8–15. |
| **1–5** | Dials a populated slot on the current page. |
| **RETURN** | Redials the last validated address. |
| **C** | Selects 40 or 80 columns for the next call. |

All settings live in RAM. Starting a program sends no modem commands. **I** is optional. It sends `ATF0B38400` on SwiftLink or `ATF0B57600` on Turbo232 and User Port, followed by carriage return. It does not send `AT&W`. A modem already at the target speed can be used immediately. For modems with different configuration commands, set the speed and flow control using the modem's own setup.

Dialing from the menu sends `ATD host:port` followed by carriage return. Modem responses appear in the terminal. If a modem requires another dial syntax, use **F5** and enter its command directly. A modem connected to a BBS may interpret typed commands as text for the BBS. Follow its documented escape and hang-up procedure.

During a session, **Commodore+F1** or **F8** returns to the menu. The driver releases the serial interface. A modem without DTR hang-up may keep the remote call open. **F5** then resumes direct access. The client does not send a blind escape sequence or automatically disconnect when the string `NO CARRIER` appears in the data.

## Diagnostics

| Symptom | Check |
|---|---|
| ACIA NOT FOUND | Confirm the cartridge model and selected base address. |
| SERIAL TIMEOUT | Check the modem's speed, CTS and RTS wiring. The timeout applies to a stalled command or transmission. An idle terminal can wait indefinitely. |
| SERIAL DATA ERROR | A framing error, parity error, overrun or invalid stop bit interrupted reception. Check 8N1, clock speed and hardware flow control. |
| Missing or doubled bytes | Check that the bridge honors RTS one byte at a time. Try a small RTS adjustment. |

The default RTS timing is 21 steps on SwiftLink, 14 on Turbo232 and 13 on User Port. ACIA steps are roughly five CPU clocks plus fixed overhead per pulse. User Port steps are six clocks each. The driver can release RTS early once it detects a start bit.

## Protocol and audio

All programs send a 22-byte padded terminal ID followed by Turbo56K version bytes `00 08`. SwiftLink uses `RTRETROTERM-SL OMEGA64` because RetroBBS recognizes that prefix when it selects the initial audio rate. The other serial IDs are `RTOMEGATERM 1.0 232` and `RTOMEGATERM 1.0 UP`. The PAL MUCSUFLI command is announced separately through the feature table.

Audio command `$83` carries two four-bit samples per byte, low nibble first. Command `$84` accepts SID register frames. **X** or **Space** requests cancellation of either stream. The native Mahoney command `$87` needs 15,891 bytes/s for the PAL profile, or 158,910 bits/s in 8N1 before control traffic. A 57,600 bps link carries at most 5,760 bytes/s. The serial builds therefore advertise `$87` as unsupported. The native Ultimate program keeps its existing player.

## Implementation and tests

The hardware configuration and timing follow the C64 implementation in Retroterm by Jorge Castillo and Pablo Roldán. The serial builds have their own foreground transport in `source/serial.asm`. The ACIA driver preserves incoming characters during outgoing replies. The User Port driver gates reception, samples the wire in software and schedules visible-screen transfers away from VIC-II badlines. During PCM playback the screen is blanked and the previous byte plays while the next arrives.

Run `make test` from the repository root. The serial tests execute the relocated binaries in py65 with modeled registers and bit timing. Real modem response times, electrical behavior, VIC-II bus contention and analog SID output still require hardware verification.
