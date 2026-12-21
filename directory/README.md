# OmegaTerm BBS directory

The 21 December 2026 snapshot contains **116 distinct TCP destinations** and 44 empty slots. It includes entries that the sources mark offline or unverified. No BBS was called while building the disk.

| Pages | Group | Destinations | Source |
|---|---|---:|---|
| 01–02 | RetroBBS | 10 | [SolidState RetroBBS monitor](https://solidstate.com.ar/bbsstatus/) |
| 03–17 | C64 / 128 | 71 | [Microtown, C64 PETSCII](https://docs.google.com/spreadsheets/d/1XxfQqUmxNPmz7wQftwk5Wv0Dbiq1Pq6gQhDzupTpPiE/edit#gid=440815239) |
| 18–19 | More PETSCII | 9 | [Other hosts](https://docs.google.com/spreadsheets/d/1XxfQqUmxNPmz7wQftwk5Wv0Dbiq1Pq6gQhDzupTpPiE/edit#gid=2094247960) |
| 20–22 | Amiga | 14 | [Amiga tab](https://docs.google.com/spreadsheets/d/1XxfQqUmxNPmz7wQftwk5Wv0Dbiq1Pq6gQhDzupTpPiE/edit#gid=1876072725) |
| 23–25 | Login / connect issues | 12 | [Problem listings](https://docs.google.com/spreadsheets/d/1XxfQqUmxNPmz7wQftwk5Wv0Dbiq1Pq6gQhDzupTpPiE/edit#gid=1430063173) |
| 26–32 | Personal | 0 | 35 slots reserved for you |

Thanks to Microtown BBS for maintaining the [Commodore 64 BBS List](https://www.c64bbslist.com/) and to SolidState for the RetroBBS monitor. The CSV includes board names and routing information. It omits operator names, notes and changing status indicators. The MIT license covers OmegaTerm software. The source directories are maintained independently.

## Import decisions

- A separate destination is available for each listed port. The Lost Chord identifies 40- and 80-column ports. Set the width manually with **C**.
- Atlantis and Surf Shop share one host and port. Both names appear in one searchable record. Surf Shop II has its own port.
- The [Crazy Terminal listing](https://www.commodorebbs.com/board/crazy-terminal) supplies the missing port 6411. For [Retrograde II](https://www.telnetbbsguide.com/bbs/retrograde-ii-bbs/) the host is `cib.dyndns.org`. For [LV-426](https://bbs.amessyroom.fyi/bbs-directory/553/lv-426) the host is `lv426bbs.hopto.org`. These correct two apparent spelling errors in the source.
- One unnamed Amiga entry is identified by its hostname. Four rows in the problem tab have no address. BBS DreanC64 is available through SolidState. Land of Confusion, Remote CPU and System One had no usable address in either supplied list.
- Some entries need ASCII, ANSI or Telnet negotiation. OmegaTerm sends raw PETSCII and Turbo56K. Inclusion in the phone book does not establish protocol compatibility.

## Maintain the snapshot

Edit [boards.csv](boards.csv) and run `make disk`. Each row contains a group, a display name of up to 27 characters, and a host with a decimal port. The complete address can use up to 35 characters. For a reproducible build, the disk generator reads the local CSV without downloading anything. Group sizes are defined in [tools/book.py](../tools/book.py) and [source/directory.asm](../source/directory.asm).

`OMEGA.BOOK` is a 10,240-byte sequential file with 160 fixed 64-byte records. The address uses 36 bytes and the name uses the next 28. Both fields are uppercase, zero-terminated and padded with zeros. An unused record is all zeros. The PRG embeds the same bytes. It starts with those defaults each time it is loaded. Press **F7** after launch to restore a saved copy from the selected drive.
