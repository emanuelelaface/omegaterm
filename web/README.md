# OmegaTerm in a browser

A PETSCII and Turbo56K 0.8 terminal by Emanuele Laface ([emanuelelaface](https://github.com/emanuelelaface)). It is a web page with nothing to install. Open [omegabbs.scumm.it](https://omegabbs.scumm.it), or [host it](#host-it-on-your-own-server) on your own server.

A browser cannot open TCP connections, so a small gateway on the web server calls the BBS and carries its bytes over a WebSocket:

```
browser  --https, wss-->  Apache  --ws-->  websockify on 127.0.0.1:16400  --TCP-->  BBS
```

The page needs a recent browser. It is tested with Chrome. On [a phone or tablet](#on-a-phone-or-tablet) it has its own keyboard, tested with the devices that Chrome simulates.

## First call

1. Select **40 COL** for classic BBS art, or **80 COL** for wide text. The width is fixed during a call.
2. Click a BBS or press **1–5**.
3. When RetroBBS asks for terminal detection, press **Backspace**, or **DEL** on a phone.
4. Press **Esc** to hang up or **Ctrl+F1** or **F8** to leave even during an incoming file prompt. **R** redials from the directory.

The connection is encrypted between the browser and the web server. From there to the BBS it is raw TCP. Use a dedicated BBS password. There is no ANSI emulation, Telnet option negotiation or IAC escaping. The 116 destinations include hosts reported offline and hosts that use other protocols. Inclusion does not establish that a board is reachable or compatible. The page shows [the C64 directory](../directory/README.md), with thanks to Microtown BBS and SolidState.

## HVSC and SID playback

Start a SID from HVSC as usual. **SID · reSIDfp 8580** indicates that the page is rendering the Turbo56K register stream with reSIDfp. Press **Space** to stop or **Ctrl+M** to toggle sound.

Each track starts with the master volume at 15, matching the C64 terminal. This covers tracks whose initial volume is missing from the stream. All later volume writes are honored, including fades and silence. The BBS supplies register changes at 50 frames/s. Exact timing within a frame and other missing initialization writes cannot be recovered from this stream.

## Mahoney audio

The server checks audio support at login. In **Radio** or **Podcast**, select a stream and press **Play**. With SID04 the status line shows **Mahoney 22 kHz** during playback. A SID03 server or one configured with `OMEGA_SID_MAX_HZ=16000` selects **Mahoney 16 kHz**. Press **Space** to stop or **Ctrl+M** to toggle sound. Both 40 and 80 columns work.

The web terminal requests PAL 8580 data at 21,894 samples/s (SID04) or 15,891 samples/s (SID03) and converts the SID volume codes to mono audio in software. The analogue sound of a physical SID can differ. Standard Turbo56K PCM still plays as **PCM 4-bit 11 kHz** on boards using the original command. The BBS selects the format of the stream.

## MUCSUFLI pictures

A compatible PET64 server can send both 280×184 fields using the [OmegaTerm picture extension](../docs/turbo56k.md#omegaterm-mucsufli-extension). In the Side 4 gallery use **1–4** to select an image, **M** for Koala, **V** to compare the filtered blend, unfiltered blend and individual fields, and **Q** to leave. The decoder works at either terminal width. It keeps picture data separate from text and bitmap RAM. It approximates the PAL display in software.

## Controls

| Key | Action |
|---|---|
| Up / Down, Enter | Select and call |
| Left / Right or + / − | Turn the page |
| Space, Home | Next group, first page |
| S | Find a BBS by name or address |
| C | Toggle 40/80 columns in the directory |
| ? | Show the keyboard reference |
| Ctrl+M, Ctrl+G, F11 | Audio, CRT scanlines, full screen |
| Ctrl+Shift+L | Switch between mixed case and uppercase/graphics during a call |
| Shift+Enter, Shift+Home | Line feed, clear screen |
| Ctrl+1–8 / Alt+1–8 | PETSCII colors |
| Ctrl+9 / Ctrl+0 | Reverse video on / off |
| Space during audio, F7 during file transfer | Stop audio, cancel transfer at the next block |

The last dialed address, column width, audio and scanlines are stored in the browser. No terminal transcript is stored. A call starts only when you dial.

## On a phone or tablet

A C64 keyboard opens below the screen during a call. The keyboard button at the top closes it and opens it again. With the phone on its side it starts closed, and opens next to the screen.

| Touch | Action |
|---|---|
| **SHIFT** | Shift the next key. Twice in a row locks it |
| **?!#** | Symbols, **F2**, **F4**, **F6**, **STOP** and **HOME** |
| Cursor keys, **DEL** | Hold to repeat |
| A menu entry on the screen | Press its letter |
| **[RETURN]**, **[SPACE]** or **←** on the screen | Press that key |
| A picture that fills the screen | Press **SPACE** |

A finger covers several rows of text. The name of the entry shows above the finger. Slide to another entry to correct it, or off the screen to cancel, and lift the finger to choose.

## Compatibility

- Two original 8×8 bitmap character sets, PETSCII editing, reverse video, 16 colors, cursor control, windows and scrolling. Glyphs differ slightly from a stock character ROM.
- The terminal reports the same 22-byte padded ID `RTOMEGATERM 1.0 UCI` and version bytes `00 08` as the cartridge edition. Turbo56K `$A4 01` reports the selected dimensions. The terminal preserves line breaks sent by the BBS, including those at column 40.
- Turbo56K memory blocks use an isolated 64 KiB array. Hires, multicolor, split screens, drawing commands and direct writes to the 40-column matrix are supported. The 80-column text buffer is separate. Use 40 columns for direct screen dumps.
- Mono PCM plays low nibble first in the 11 kHz rate class. reSIDfp emulates a PAL 8580 and produces mono audio at 44.1 kHz. Hardware speech output is unavailable.
- File transfers ask for consent and verify CRC-16 on blocks up to 256 bytes. The browser saves the file with its other downloads after completion. Transfers are limited to 16 MiB and 65,536 blocks. A memory transfer starting at $0801 exposes **Save PRG** for that block. OmegaTerm does not run downloaded code or emulate the BASIC interpreter.

## Host it on your own server

These steps are for Debian or Ubuntu with Apache and a site that already uses HTTPS. They expect the project in `/var/www/omegaterm`. For another folder, change the paths in `omegaterm-web.service` and in the site.

1. In `omegaterm-web.service` set `LOCAL_BOARDS` to the address of your BBS on your network, as `public.name:port=local.address:port`. Without a BBS of your own, delete that line.
2. Install the gateway and the Apache modules:

   ```sh
   sudo apt install websockify
   sudo cp /var/www/omegaterm/web/omegaterm-web.service /etc/systemd/system/
   sudo systemctl enable --now omegaterm-web
   sudo a2enmod headers proxy proxy_http proxy_wstunnel
   ```

3. In the `<VirtualHost *:443>` of the site put:

   ```apache
   DocumentRoot /var/www/omegaterm/web/ui
   AddType text/javascript .mjs
   Header set Cache-Control no-cache
   Alias /boards.csv /var/www/omegaterm/directory/boards.csv
   ProxyPass /ws ws://127.0.0.1:16400/ retry=0
   ```

4. Run `sudo systemctl restart apache2`.

After changing the service file, copy it again and run `sudo systemctl daemon-reload && sudo systemctl restart omegaterm-web`.

### Which BBSes can be called

[directory/boards.csv](../directory/boards.csv) is the list on the page and also the only list the gateway accepts. Changes apply when the page is loaded again. To offer other boards, write a CSV of your own with the same three columns and put its path in both `--token-source` and `Alias`.

The boards see the address of your web server, whoever is calling. A name in the list that points into a private network is refused, unless it is in `LOCAL_BOARDS`. Do not replace the list with a gateway that calls any address: it would be an open proxy.

### Show your callers

The list can show how many callers your own BBS has at the moment, and how many visits it has had. [Omega64 BBS](https://github.com/emanuelelaface/retrobbs) publishes these numbers by itself. Put this line in the site, next to the other `ProxyPass`, and restart Apache:

```apache
ProxyPass /bbs.json http://127.0.0.1:16401/ retry=0
```

For another BBS, serve this from `/bbs.json`:

```json
{"name": "Omega64 BBS", "online": 2, "visits": 1234}
```

The numbers show next to the BBS of that name in the list. Case, spaces and punctuation do not matter. The page reads them again every 20 seconds. Without `/bbs.json` it shows none.

### If a call fails

| What you see | Where to look |
|---|---|
| A page without the list | The browser console. `boards.csv: HTTP 404` means that the `Alias` line is missing or points to the wrong file |
| The web server could not place the call | `systemctl status omegaterm-web` and `journalctl -u omegaterm-web` |
| No answer | The BBS did not answer within 15 seconds. For your own BBS, check its address in `LOCAL_BOARDS` |

## Test

Use Node.js 24, npm and an installed Chrome. From the repository's `web` directory run

```sh
npm ci
npm test
npm run smoke
```

The Node tests cover the protocol, display, keyboard, taps, directory, file blocks, audio and WebSocket. The smoke test opens the page in Chrome with a temporary profile and stands in for the web server, the gateway and the BBS. It checks persistence, PETSCII, reSIDfp audio samples, Mahoney playback, Space cancellation, a declined and a completed file transfer, hang-up, redial, an unanswered call, and the keyboard and taps on a simulated phone. Set `CHROME` to the path of another Chromium browser to use that one. `make test` in the repository root checks which addresses the gateway accepts.

## License

The original OmegaTerm code remains under [MIT](../LICENSE). The page includes [reSIDfp 1.3.1](residfp/README.md) under GPL-2.0-or-later, so the combined page is distributed under GPL-2.0-or-later. `ui/residfp-wasm.mjs` tells visitors where its source is. Based on the protocol and behavior of OmegaTerm for C64 and Retroterm by Jorge Castillo and Pablo Roldán.
