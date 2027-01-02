# OmegaTerm BBS directory

[boards.csv](boards.csv) comes from the sources below, as they were on 2026-12-21, with later corrections. It includes entries that are offline or unverified. No BBS was called while building the disk.

| Group | In the CSV | Source |
|---|---|---|
| RetroBBS | `RetroBBS` | [SolidState RetroBBS monitor](https://solidstate.com.ar/bbsstatus/) |
| C64 / 128 | `C64` | [Microtown, C64 PETSCII](https://docs.google.com/spreadsheets/d/1XxfQqUmxNPmz7wQftwk5Wv0Dbiq1Pq6gQhDzupTpPiE/edit#gid=440815239) |
| More PETSCII | `Other` | [Other hosts](https://docs.google.com/spreadsheets/d/1XxfQqUmxNPmz7wQftwk5Wv0Dbiq1Pq6gQhDzupTpPiE/edit#gid=2094247960) |
| Amiga | `Amiga` | [Amiga tab](https://docs.google.com/spreadsheets/d/1XxfQqUmxNPmz7wQftwk5Wv0Dbiq1Pq6gQhDzupTpPiE/edit#gid=1876072725) |
| Login / connect issues | `Issues` | [Problem listings](https://docs.google.com/spreadsheets/d/1XxfQqUmxNPmz7wQftwk5Wv0Dbiq1Pq6gQhDzupTpPiE/edit#gid=1430063173), and entries moved here later |
| Personal | `Personal` | Yours |

There are 32 pages of five entries. The groups follow this order, and each of them takes the pages it needs. Personal has all the others. The web terminal shows the same pages.

Thanks to Microtown BBS for maintaining the [Commodore 64 BBS List](https://www.c64bbslist.com/) and to SolidState for the RetroBBS monitor. The CSV includes board names and routing information. It omits operator names, notes and changing status indicators. The MIT license covers OmegaTerm software. The source directories are maintained independently.

## Import decisions

- A separate destination is available for each listed port. The Lost Chord identifies 40- and 80-column ports. Set the width manually with **C**.
- Atlantis and Surf Shop share one host and port. Both names appear in one searchable record. Surf Shop II has its own port.
- The [Crazy Terminal listing](https://www.commodorebbs.com/board/crazy-terminal) supplies the missing port 6411. For [Retrograde II](https://www.telnetbbsguide.com/bbs/retrograde-ii-bbs/) the host is `cib.dyndns.org`. For [LV-426](https://bbs.amessyroom.fyi/bbs-directory/553/lv-426) the host is `lv426bbs.hopto.org`. These correct two apparent spelling errors in the source.
- One unnamed Amiga entry is identified by its hostname. Four rows in the problem tab have no address. BBS DreanC64 is available through SolidState. Land of Confusion, Remote CPU and System One had no usable address in either supplied list.
- Some entries need ASCII, ANSI or Telnet negotiation. OmegaTerm sends raw PETSCII and Turbo56K. Inclusion in the directory does not establish protocol compatibility.

## Maintain the list

Edit [boards.csv](boards.csv), then write it into the [D64](../build/omegaterm.d64):

```sh
python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt    # only once
.venv/bin/python tools/disk.py
```

This needs no assembler, because the programs do not depend on the list. Commit the CSV and the D64 together: the build on GitHub fails if they do not match.

Each row contains a group, a display name of up to 27 characters, and a host with a decimal port. The complete address can use up to 35 characters. The disk generator does not download anything.

## OMEGA.BOOK

The C64 PRG starts with empty slots. On the [D64](../build/omegaterm.d64), `OMEGATERM` is the bootable PRG and `OMEGA.BOOK` is the internal **SEQ** file containing the BBS list. The file format matches the earlier disk-based OmegaTerm directory. Press **F7** at the local dialer to read it. **D** cycles drives 8–15. **F1** and **RETURN** work without the disk. Use F7 again after a MUCSUFLI session.

The file is exactly **10,240 bytes**, with no PRG load address or header. Each of the 160 records occupies 64 bytes. A record holds a 36-byte address field followed by a 28-byte display name. Both are uppercase ASCII terminated by zero and padded with zeros. An unused record contains 64 zeros. The editor changes the RAM copy. To make a permanent change, edit the CSV.

The last record is never used. Its display name has five letters, the first pages of the groups after RetroBBS: `@` is page 1, `A` is page 2 and so on. Lists without them use pages 3, 18, 20, 23 and 26, which were fixed in earlier versions. Those versions load the new lists too, but show the titles of the groups on the old pages.

The [web terminal](../web/README.md) reads the same CSV, and its gateway only calls the boards listed there. It shows changes as soon as the page is loaded again.
