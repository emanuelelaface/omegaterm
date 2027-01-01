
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
| `$87` | `135` | OmegaTerm Mahoney legacy stream, one mode byte |
| `$88` | `136` | OmegaTerm Mahoney high-rate capability and stream, one mode byte |

<br>

### Graphics Mode

| Hex | Dec | Description
|:---:|:---:|------------
| `$90` | `144` | Returns to the default text mode<br>**Parameters**<br>- Page Number : 1 byte<br>- Border Color : 1 byte<br>- Background Color : 1 byte
| `$91` | `145` | Switches to hi-res bitmap mode<br>**Parameters**<br>- Page Number : 1 byte<br>- Border Color : 1 byte
| `$92` | `146` | Switches to multicolor bitmap mode <br> **Parameters**<br>- Page Number : 1 byte<br>- Border Color : 1 byte<br>- Background Color : 1 byte<br>**Only for Plus/4:**<br>- Multicolor 3 color : 1 byte

<br>

### OmegaTerm serial clients

The [serial programs](serial.md) return `01 0A` (SwiftLink) or `01 0B` (Turbo232 and User Port) for `A4 02`. All three return `02 00 09` for `A4 06`, indicating four-bit mono PCM clocked by the link. They return `80` for both `A3 87` and `A3 88`. Use `83` for PCM and `84` for SID register frames.

### OmegaTerm Mahoney extension

A compatible server queries `FF A3 87 FE` at login. A reply of `01` means the terminal accepts command `87` with one parameter. The terminal ID alone does not establish support. Query `FF A3 88 FE` separately: only `01` permits high-rate mode. The web terminal and the SID04 native UCI client advertise `$88`. Older versions can still negotiate `$87`. Keep the `A4 06` audio descriptor for standard 4-bit PCM (`83`).

| Direction | Bytes in hex | Meaning |
|---|---|---|
| Server to terminal | `FF 87 01` | Start legacy 16 kHz playback. Mode 00 selects ~11 kHz. |
| Server to terminal | `FF 88 02` | Start high-rate playback only if A3 88 returned 01. |
| Terminal to server | `2D` or `3E` from the web terminal | Low seven bits give the clock period. Bit 7 is clear for 8580 and set for 6581. Legacy PAL uses 62 cycles, legacy NTSC uses 64. High-rate PAL uses 45 (2D), NTSC 46 (2E). |
| Server to terminal | 768 bytes per record | Encoded SID register values. Only `FF` at offset 767 marks the final record. |
| Terminal to server | `01` | One credit per complete non-final record while playing. |
| Terminal to server | `FF` | On C64, X or Space requests cancellation. Finish any records already in transit and send the final record. |
| Terminal to server | `00` | Final playback or cancellation complete. |
| Server to terminal | `FE` | Leave command mode. This byte can follow the final record immediately. |

The web terminal requests the PAL 8580 profile. The high rate is round(985248 / 45) = 21,894 Hz. The legacy fast rate is round(985248 / 62) = 15,891 Hz. A mode byte of `00` selects 89 cycles on the web terminal (11,070 Hz). A partial final record uses the chip's silence code for padding up to offset 766. The web decoder repeats sample 766 at the marker. Server SID03 limits the number of unacknowledged regular records to five. SID04 retains five for legacy clients and permits eight for high-rate UCI. SID04 resamples to the exact clock rate reported by the client: 21,894 or 22,233 Hz for the high profile. The same calibrated 6581/8580 transfer curves and record framing are used.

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
