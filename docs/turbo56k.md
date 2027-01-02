
<div align = center>

![logo](turbo56k.png)

</div>

# Turbo56K v0.8


Jorge Castillo created **Turbo56K** to transfer files over a software-driven 57,600 bps RS-232 link on the Commodore 64. The protocol now supports 4-bit PCM audio, bitmap graphics, SID and PSG music streaming, and other features.

This reference covers the protocol across several platforms. See the [implementation notes](implementation.md) for the capabilities of OmegaTerm on the C64.

A typical command sequence starts with **CMDON** (`$FF`), followed by a command byte with bit 7 set and any parameters that command requires. **CMDOFF** (`$FE`) ends the sequence. Some commands leave command mode automatically. Send CMDOFF at the end of the sequence even in those cases.

The following sequence selects high-resolution bitmap mode on page 0 with a blue border and then leaves command mode.

```text
$FF $91 $00 $06 $FE
```

## Reserved Characters

| Hex | Dec | Description
|:---:|:---:|------------
| `$FF` | `255` | Enters command mode
| `$FE` | `254` | Exits command mode

<br>

## Commands

<br>

### Data Transfer

| Hex | Dec | Description
|:---:|:---:|------------
| `$80` | `128` | Sets the memory pointer for the next transfer <br>**Parameters**<br>- Destination Address : 2 bytes : low \| high
| `$81` | `129` | Selects preset address for the next transfer <br>**Parameters**<br>- Preset Number : 1 byte
| `$82` | `130` | Start a memory transfer<br>**Parameters**<br>- Transfer Size : 2 bytes : low \| high
| `$83` | `131` | Starts audio streaming until receiving a `$00` character
| `$84` | `132` | Starts chiptune streaming until receiving a data block with size `0`, or interrupted by the user
| `$85` | `133` | `New v0.6`<br><br>Sets the stream and write order of the registers for SID streaming<br>**Parameters**<br> - Stream : 25 bytes
| `$86` | `134` | `New v0.7`<br><br>Starts a file transfer (to be saved on a storage device client side)
| `$87` | `135` | OmegaTerm Mahoney stream at 16 kHz, one mode byte |
| `$88` | `136` | OmegaTerm Mahoney stream at 22 kHz, one mode byte. Replaced by `$89` on the C64 |
| `$89` | `137` | OmegaTerm 8-bit stream at 31 or 32 kHz, one reserved byte |

<br>

### Graphics Mode

| Hex | Dec | Description
|:---:|:---:|------------
| `$90` | `144` | Returns to the default text mode<br>**Parameters**<br>- Page Number : 1 byte<br>- Border Color : 1 byte<br>- Background Color : 1 byte
| `$91` | `145` | Switches to hi-res bitmap mode<br>**Parameters**<br>- Page Number : 1 byte<br>- Border Color : 1 byte
| `$92` | `146` | Switches to multicolor bitmap mode <br> **Parameters**<br>- Page Number : 1 byte<br>- Border Color : 1 byte<br>- Background Color : 1 byte<br>**Only for Plus/4:**<br>- Multicolor 3 color : 1 byte

<br>

### OmegaTerm serial clients

The [serial programs](serial.md) return `01 0A` (SwiftLink) or `01 0B` (Turbo232 and User Port) for `A4 02`. All three return `02 00 09` for `A4 06`, indicating four-bit mono PCM clocked by the link. They return `80` for `A3 87`, `A3 88` and `A3 89`. Use `83` for PCM and `84` for SID register frames.

### OmegaTerm Mahoney extension

The terminal ID does not tell which of these commands a terminal has. Query each of them at login with `FF A3 xx FE`: a reply of `01` means that it is there. Keep the `A4 06` audio descriptor for standard 4-bit PCM (`83`).

| Command | Rate | C64 with Ultimate | Web terminal |
|---|---|---|---|
| `$89` | 31 or 32 kHz | from the SID05 version | from the SID05 version |
| `$88` | 22 kHz | only the SID04 version | yes |
| `$87` | 16 kHz | yes | yes |

The samples for a C64 are settings of the SID volume register, from the transfer curves of the 6581 and 8580 in `common/omega_sid.py` of RetroBBS. The server resamples to the exact clock of the terminal. In all of them the stream ends with the last record, `FE` can follow it immediately, and the terminal sends `00` when it has finished.

#### `$89`

| Direction | Bytes in hex | Meaning |
|---|---|---|
| Server to terminal | `FF 89 00` | Start. The parameter is reserved. |
| Terminal to server | `60` | The C64 is PAL and has an 8580. Add `01` for NTSC, `80` for a 6581. The rate is the CPU clock divided by 32: 30,789 Hz or 31,960 Hz. |
| | `62` | Web terminal. Unsigned linear samples, 32,000 Hz. |
| | `00` | Not now: a program from the BBS has taken the memory of the player, or the CPU does not run at 1 MHz. Send `FE` and use `$87`. |
| Server to terminal | 512 bytes per record | Byte 2n is sample n and byte 2n+1 is sample 256+n, for n from 0 to 255. |
| Terminal to server | `77` to `FE` | Four records have been used: send four more. The value is `77` plus the number of half records ready to be played. `77` itself means that nothing is playing, as at the start or after the data came late. |
| Terminal to server | `FF` | X or Space. Send a last record now, after those already on their way. |
| Terminal to server | `00` | Finished. |

At most 24 records may be waiting for an answer. The last byte of the last record is `F0` or more. Use `F0`, a volume of zero for a C64. In all the others it must be lower. The silence is `00` for the 6581, `37` for the 8580 and `80` for the web terminal.

#### `$87` and `$88`

| Direction | Bytes in hex | Meaning |
|---|---|---|
| Server to terminal | `FF 87 01` | Start at 16 kHz. Mode `00` selects about 11 kHz. |
| Server to terminal | `FF 88 02` | Start at 22 kHz. |
| Terminal to server | one byte | The low seven bits give the clock period. Bit 7 is set for a 6581. `$87` uses 62 cycles on PAL and 64 on NTSC, or 89 and 93 in mode `00`. `$88` uses 45 and 46. The web terminal asks for PAL and 8580. |
| Server to terminal | 768 bytes per record | Encoded SID register values. Only `FF` at offset 767 marks the final record. |
| Terminal to server | `01` | One credit per complete non-final record while playing. |
| Terminal to server | `FF` | X or Space. Finish any records already in transit and send the final record. |
| Terminal to server | `00` | Final playback or cancellation complete. |

At most five records may be waiting for an answer with `$87`, eight with `$88`. A partial final record is filled up with silence. The web decoder repeats sample 766 at the marker.

### OmegaTerm MUCSUFLI extension

This experimental command is specific to compatible OmegaTerm clients and servers. Check for both `$A3 $93` returning `$04` and `$A4 $05` returning `$01 $80` before sending it. The terminal ID alone cannot distinguish builds.

| Bytes | Meaning |
|---|---|
| `FF 93 01 vv 3E 7A` | Command mode, opcode, format 1, view and little-endian payload length 31,294 |
| 14 bytes | Seven VIC-II color indices per field, each from 0 to 15 |
| 184 × 170 bytes | Rows in order 91, 92, 90, 93 and so on outwards. Each row has 35 attribute bytes per field, 35 bitmap bytes per field and 15 sprite bytes per field |
| `FE` | End of command mode |

The first two views alternate fields on PAL hardware. The web terminal blends the fields with an approximate PAL filter for view 0 and without it for view 1. Views 2 and 3 select field A and B respectively. Inside the declared payload, `FF` and `FE` are ordinary data bytes. After the payload the server waits for a key before sending further commands.

The first of the five sprites, bytes 0 to 2 of each 15, covers picture columns 8 to 55. If it is empty in every row of both fields, the C64 viewer uses it to hide the three screen columns that the VIC-II cannot colour in this mode, and everything around the picture is black. With any dot in it the viewer keeps all five sprites in the picture and draws the light frame of the original slideshow. The web terminal always shows black.

### Drawing Primitives

| Hex | Dec | Description
|:---:|:---:|------------
| `$98` | `152` | `New v0.8` Clears graphic screen
| `$99` | `153` | `New v0.8` Set pen color<br> **Parameters**<br>- Pen Number: 1 byte<br>- Color index: 1 byte
| `$9A` | `154` | `New v0.8` Plot point<br> **Parameters**<br>- Pen Number: 1 byte<br>- X coordinate: 2 bytes<br>- Y coordinate: 2 bytes
| `$9B` | `155` | `New v0.8` Line<br> **Parameters**<br>- Pen Number: 1 byte<br>- X1: 2 bytes<br>- Y1: 2 bytes<br>- X2: 2 bytes<br>- Y2: 2 bytes
| `$9C` | `156` | `New v0.8` Box<br> **Parameters**<br>- Pen Number: 1 byte<br>- X1: 2 bytes<br>- Y1: 2 bytes<br>- X2: 2 bytes<br>- Y2: 2 bytes<br>- Fill: 1 byte
| `$9D` | `157` | `New v0.8` Circle/Ellipse<br> **Parameters**<br>- Pen Number: 1 byte<br>- X: 2 bytes<br>- Y: 2 bytes<br>- rX: 2 bytes<br>- rY: 2 bytes
| `$9E` | `158` | `New v0.8` Fill<br> **Parameters**<br>- Pen Number: 1 byte<br>- X: 2 bytes<br>- Y: 2 bytes

<br>

### Connection Management

| Hex | Dec | Description
|:---:|:---:|------------
| `$A0` | `160` | Selects the screen as the output for the received characters, exits command mode
| `$A1` | `161` | Selects the optional hardware voice synthesizer as the output for the received characters, exits command mode.<br><br> (*Valid only for the microsint + rs232 / Wi-Fi board*)
| `$A2` | `162` | Request terminal ID and version
| `$A3` | `163` | `New v0.6` Query support for the command passed as the one-byte parameter. If bit 7 of the reply is set, the command is unsupported. Otherwise the reply gives the parameter count in bytes. In this build, `$85` returns 25.
| `$A4` | `164` | `New v0.8` Query a client subsystem by its one-byte ID. The first reply byte gives the number of bytes that follow. Zero indicates an unsupported subsystem. See the subsystem tables below.

<br>

### Screen Management

In OmegaTerm 1.0, columns are zero-based, from 0 to 39 or 0 to 79. The
row in `$B0` and `$B4` is relative to the window. `$B1` fills an absolute
screen row using a screen code. In wide mode `$B5` also accepts 24 as the
top row of a single-line window. Use the text stream for wide characters.
Direct writes to `$0400` and `$D800` still target the standard C64 page.

| Hex | Dec | Description
|:---:|:---:|------------
| `$B0` | `176` | Moves the text cursor<br>**Parameters**<br> - Column : 1 byte <br> - Row : 1 byte <br><br> Exits command mode
| `$B1` | `177` | Fills a text screen row with a given <br> character, text cursor is not moved<br>**Parameters**<br>- Screen Row : 1 byte <br>- Fill Character : 1 byte : *C64 Screen Code*
| `$B2` | `178` | Enables or disables the text cursor<br>**Parameters**<br>- Enable : 1 byte
| `$B3` | `179` | Screen split<br>**Parameters**<br>- Modes : 1 byte<br>  `Bit 0 - 4` : Split Row `1 - 24`<br>  `Bit 7` : Bitmap Graphics Mode in top section<br>    `0` : Hires<br>    `1` : Multicolor <br><br> - Background Color : 1 byte<br>  `Bit 0 - 3` : Top Section<br>  `Bit 4 - 7` : Bottom Section
| `$B4` | `180` | `New v0.7`<br><br>Get text cursor position, returns 2 characters, column and row.
| `$B5` | `181` | Set text window<br>**Parameters**<br> - Top Row : 1 byte : `0 - 23`<br> - Bottom Row : 1 byte : `1 - 24`
| `$B6` | `182` | `New v0.7`<br><br>Scroll the text window up or down x rows<br>**Parameters**<br> - Row count: 1 byte -128/+127
| `$B7` | `183` | `New v0.7`<br><br>Set ink color<br>**Parameters**<br> - Color index: 1 byte
<br>

### Preset Addresses

*For command `$81`*

#### Commodore 64 & Plus/4
| Hex | Dec | Description
|:---:|:---:|:------------
| `$00` | `0` | Text page `0`
| `$10` | `16` | Bitmap page `0`
| `$20` | `32` | Color RAM

*The current version of **OmegaTerm** supports only a single text / bitmap page.*<br>*For this C64 build, use the exact preset values in the table. Other values select the BASIC program area at `$0801`.*
<br>
#### MSX1

| Hex | Dec | Description
|:---:|:---:|:------------
| `$00` | `0` | Text/name table page `0`
| `$10` | `16` | Pattern table page `0`
| `$20` | `32` | Color table

*Other values currently select `$4000` (RAM page 1).*

### Subsystems

*For command `$A4`*

##### `$00`: Platform/Refresh rate

Reply length: 2 bytes

| Position | Value
|:---:|:---
| 0 | 1
| 1 | bits 0-6: platform<br> bit 7: Refresh rate

###### Platform:

| Value | Platform
|:---:|:---
| 0 | C64
| 1 | Plus/4
| 2 | MSX
| 3 | `reserved` C128
| 4 | `reserved` VIC20
| 5 | `reserved` ZX Spectrum
| 6 | `reserved` Atari
| 7 | `reserved` Apple II
| 8 | `reserved` Amstrad
| 9 | `reserved` Amiga
| 10 | `reserved` PET

###### Refresh rate:

| Value | Meaning
|:---:|:---
| 0 | 50Hz
| 1 | 60Hz


##### `$01`: Text screen size

OmegaTerm returns `02 28 19` in 40-column mode or `02 50 19` in 80-column mode.

| Position | Value
|:---:|:---
| 0 | 2
| 1 | Columns
| 2 | Rows

##### `$02`: Connection speed

Reply length: 2 bytes

| Position | Value
|:---:|:---
| 0 | 1
| 1 | <br>0: Network<br>1: 300bps<br>2: 600bps<br>3: 1200bps<br>4: 1800bps<br>5: 2400bps<br>6: 4800bps<br>7: 9600bps<br>8: 19200bps<br>9: 28800bps<br>10: 38400bps<br>11: 57600bps<br>12: 76800bps<br>13: 115200bps

##### `$03`: RAM size

Reply length: 3 bytes

| Position | Value
|:---:|:---
| 0 | 2
| 1-2 | RAM size in Kilobytes (little-endian)

##### `$04`: VRAM size

Reply length: 3 bytes

| Position | Value
|:---:|:---
| 0 | 2
| 1-2 | VRAM size in Kilobytes (little-endian)

##### `$05`: Graphic modes (platform dependent)

Reply length: 2 bytes

| Position | Value
|:---:|:---
| 0 | 1
| 1 | Graphic modes available

###### C64:

In addition to Hires and Multicolour

| bit | Mode
|:---:|:---
| 0 | FLI
| 1 | AFLI
| 7 | MUCSUFLI, private OmegaTerm extension |

###### C128:

In addition to Hires and Multicolour

| bit | Mode
|:---:|:---
| 0 | FLI
| 1 | AFLI
| 2 | VDC
| 3 | VDCI

###### MSX:

In addition to Screen2

| bit | Mode
|:---:|:---
| 0 | Screen 3
| 1 | Screen 4
| 2 | Screen 5
| 3 | Screen 6
| 4 | Screen 7
| 5 | Screen 8
| 6 | Screen 10
| 7 | Screen 12

###### Amiga:

| Value | Chipset
|:---:|:---
| 0 | OCS
| 1 | ECS
| 2 | AGA

##### `$06`: Audio (platform dependent)

Reply length: 3 bytes

| Position | Value
|:---:|:---
| 0 | 2
| 1 | Synthesizers
| 2 | PCM

###### Synthesizers

###### Commodore 64/128

| bit | Meaning
|:---:|:---
| 0-3 | Installed SID(s)-1
| 4 | OPL present
| 5 | microSynth present
| 6 | Magic Voice present

###### MSX

| bit | Meaning
|:---:|:---
| 0 | MSX Audio present
| 1 | MSX Music present
| 2 | OPL3 present

###### PCM

| bit | Meaning
|:---:|:---
| 0-1 | bits per sample (1(PWM)/4/8/16)
| 2 | Channels (1/2)
| 3 | Connection speed dependent sample rate
| 4 | 11025Hz sample rate
| 5 | 16000Hz sample rate
| 6 | 22050Hz sample rate
| 7 | Delta compression
