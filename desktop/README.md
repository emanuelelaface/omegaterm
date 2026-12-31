# OmegaTerm Desktop 1.0.4

A PETSCII and Turbo56K 0.8 terminal by Emanuele Laface ([emanuelelaface](https://github.com/emanuelelaface)). The Electron main process opens a **direct TCP connection** from this computer to the BBS. No relay, browser extension, cartridge, ROM or serial adapter is required.

## Open a portable build

- **Windows x64** — Extract the complete ZIP and open **OmegaTerm.exe**. Keep the executable, DLLs and resources together.
- **macOS 13 or later** — Use the arm64 archive for Apple silicon or x64 for Intel. Extract it and open **OmegaTerm.app**.
- **Linux x64** — For this version, run from source. If you have an AppImage, make it executable and launch it. A graphical session and support for Chromium sandboxing are required. On systems without FUSE, use the AppImage option `--appimage-extract-and-run` or run from source.

These are community builds. Windows packages have no publisher signature. macOS packages use an ad hoc signature and are not notarized. If your system blocks a build, use the source instructions below or a package signed by a publisher you trust.

## First call

1. Select **40 COL** for classic BBS art, or **80 COL** for wide text. The width is fixed during a call.
2. Click a BBS or press **1–5**. **F1** accepts a DNS name, IPv4 address or bracketed IPv6 address with an optional port, for example `127.0.0.1:6400`. The default port is 6400. Hayes prefixes such as `ATD 127.0.0.1:6400` are optional.
3. When RetroBBS asks for terminal detection, press **Backspace**.
4. Press **Esc** to hang up or **Ctrl+F1** or **F8** to leave even during an incoming file prompt. **R** redials from the directory.

This is unencrypted raw TCP. Use a dedicated BBS password. There is no TLS, ANSI emulation, Telnet option negotiation or IAC escaping. The 116 preloaded destinations include hosts reported offline and hosts that use other protocols. Inclusion does not establish that a board is reachable or compatible. The directory is bundled from [the C64 snapshot](https://github.com/emanuelelaface/omegaterm/tree/main/directory) with thanks to Microtown BBS and SolidState.

## HVSC and SID playback

Start a SID from HVSC as usual. **SID · reSIDfp 8580** indicates that the desktop app is rendering the Turbo56K register stream locally with reSIDfp. Press **Space** to stop or **Ctrl+M** to toggle sound. The emulator is bundled with the app.

Each track starts with the master volume at 15, matching the C64 terminal. This covers tracks whose initial volume is missing from the stream. All later volume writes are honored, including fades and silence. The BBS supplies register changes at 50 frames/s. Exact timing within a frame and other missing initialization writes cannot be recovered from this stream.

## Mahoney audio

The server checks audio support at login. In **Radio** or **Podcast**, select a stream and press **Play**. With SID04 the status line shows **Mahoney 22 kHz** during playback. A SID03 server or one configured with `OMEGA_SID_MAX_HZ=16000` selects **Mahoney 16 kHz**. Press **Space** to stop or **Ctrl+M** to toggle sound. Both 40 and 80 columns work.

The desktop client requests PAL 8580 data at 21,894 samples/s (SID04) or 15,891 samples/s (SID03) and converts the SID volume codes to mono audio in software. The analogue sound of a physical SID can differ. The computer needs no cartridge, SID or local FFmpeg installation. Standard Turbo56K PCM still plays as **PCM 4-bit 11 kHz** on boards using the original command. The BBS selects the format of the stream.

## MUCSUFLI pictures

A compatible PET64 server can send both 280×184 fields using the [OmegaTerm picture extension](../docs/turbo56k.md#omegaterm-mucsufli-extension). In the Side 4 gallery use **1–4** to select an image, **M** for Koala, **V** to compare the filtered blend, unfiltered blend and individual fields, and **Q** to leave. The desktop decoder works at either terminal width. It keeps picture data separate from text and bitmap RAM. It approximates the PAL display in software.

## Controls

| Key | Action |
|---|---|
| Up / Down, Enter | Select and call |
| Left / Right or + / − | Turn the page |
| Space, Home, P | Next group, first page, personal pages |
| S, then type and press Enter | Find a name or address and highlight it in the directory |
| F3 or right-click | Edit the selected entry, clear it or restore its bundled value |
| C | Toggle 40/80 columns in the directory |
| ? | Show the keyboard reference |
| Ctrl+M, Ctrl+G, F11 | Audio, CRT scanlines, full screen |
| Ctrl+Shift+L | Switch between mixed case and uppercase/graphics during a call |
| Shift+Enter, Shift+Home | Line feed, clear screen |
| Ctrl+1–8 / Alt+1–8 | PETSCII colors |
| Ctrl+9 / Ctrl+0 | Reverse video on / off |
| Space during audio, F7 during file transfer | Stop audio, cancel transfer at the next block |

Directory changes, the last dialed address, column width, audio and scanlines are stored locally in the application's browser profile. The profile does not store a terminal transcript. Raw TCP calls start only when you dial. There is no background polling of the directory.

## Compatibility

- Two original 8×8 bitmap character sets, PETSCII editing, reverse video, 16 colors, cursor control, windows and scrolling. Glyphs differ slightly from a stock character ROM.
- OmegaTerm Desktop uses direct TCP and reports the same 22-byte padded ID `RTOMEGATERM 1.0 UCI` and version bytes `00 08` as the cartridge edition. Turbo56K `$A4 01` reports the selected dimensions. The terminal preserves line breaks sent by the BBS, including those at column 40.
- Turbo56K memory blocks use an isolated 64 KiB array. Hires, multicolor, split screens, drawing commands and direct writes to the 40-column matrix are supported. The 80-column text buffer is separate. Use 40 columns for direct screen dumps.
- Mono PCM plays low nibble first in the 11 kHz rate class. reSIDfp emulates a PAL 8580 and produces mono audio at 44.1 kHz. Hardware speech output is unavailable.
- File transfers ask for consent, verify CRC-16 on blocks up to 256 bytes and offer a native save dialog after completion. Transfers are limited to 16 MiB and 65,536 blocks. A memory transfer starting at $0801 exposes **Save PRG** for that block. OmegaTerm does not run downloaded code or emulate the BASIC interpreter.

## Run or build from source

Use Node.js 24 and npm. From the repository's `desktop` directory run

```sh
npm ci
npm start
```

The first run may download Electron. The source layout also needs the parent directory's `LICENSE` and `directory/boards.csv`. The app has no production npm dependencies beyond the Electron runtime.

```sh
npm test
npm run smoke
npm run pack
```

The Node tests cover the protocol, display, keyboard, directory, file blocks and audio. The smoke test opens a real Electron window with a temporary profile and a TCP listener on loopback. It checks persistence, IPC, a partial transfer, hang-up, redial, reSIDfp audio samples, Mahoney playback, Space cancellation and a refused connection. It needs a graphical desktop. The existing `tools/bench_server.py` at the repository root also works. Run it with `--columns` and dial `127.0.0.1:6400`.

From the **repository root**, `make desktop` builds and verifies the Windows x64, macOS arm64 and macOS x64 ZIPs in `build/`. It installs the locked npm dependencies, runs the Node tests and checks each Electron download against the SHA-256 hashes in the pinned npm package. Use Python 3.10+, Node.js 24, npm, Make, curl, zip and unzip on macOS or Linux. For macOS targets, install the Xcode command line tools on a Mac or set `RCODESIGN` to the path of `rcodesign` on Linux. For offline runtime downloads, point `ELECTRON_ZIP_DIR` at a directory containing the original Electron ZIPs.

To package just one target, run `npm ci --ignore-scripts` and `npm test` in `desktop/`, then run `python3 tools/desktop.py Windows-x64`, `python3 tools/desktop.py macOS-arm64` or `python3 tools/desktop.py macOS-x64` from the repository root.

The host-specific `npm run pack` command creates a portable application directory under `desktop/dist`. Move previous builds before rebuilding. To cross-package from an extracted, checksum-verified Electron ZIP, use `node pack.mjs /path/to/distribution win32 x64` or the corresponding platform and architecture. Use a Unix host to preserve symlinks for macOS. Mac packaging uses codesign on macOS and requires rcodesign on other hosts. Zip the Windows or macOS output, preserving symbolic links on macOS. Linux output is an AppDir suitable for appimagetool.

## License

The original OmegaTerm code remains under MIT. This desktop distribution includes [reSIDfp 1.3.1](residfp/README.md) under GPL-2.0-or-later. The combined application is distributed under GPL-2.0-or-later with the source, build scripts and LICENSE-reSIDfp.txt included.

See LICENSE-OmegaTerm.txt in the portable distribution or the [project license](https://github.com/emanuelelaface/omegaterm/blob/main/LICENSE). Based on the protocol and behavior of OmegaTerm for C64 and Retroterm by Jorge Castillo and Pablo Roldán. Electron and Chromium notices accompany the runtime.
