# Optional RetroBBS 0.61 support for 80 columns

OmegaTerm works as a client by itself. This patch is for the **operator of
a RetroBBS server** that still wraps PET64 text at 40 columns. It applies to
the 0.61 source layout with `common/connection.py` and `common/turbo56k.py`.
It makes no changes to disks or software on the C64.

## Install on the server

Keep a copy of the two server files or use a clean checkout. Copy
`retrobbs-0.61-80col.patch` to the RetroBBS root directory. Run these commands
from that directory.

```sh
git apply --check retrobbs-0.61-80col.patch
git apply retrobbs-0.61-80col.patch
```

If the check fails, compare the two files with the patch. A different
revision may already have width negotiation or may use different names.
Restart RetroBBS after applying the patch. Reconnect once in each width.

To undo this patch, run the following command and restart the server.

```sh
git apply --reverse retrobbs-0.61-80col.patch
```

## What changes

For the `OMEGATERM 1.0 UCI` and legacy `RETROTERM 0.30 UCI` PET64 identifiers with Turbo56K 0.8, the server
asks for the screen dimensions before constructing the parser and templates.
Only an 80×25 answer selects a private copy of the encoder with that width.
Other sessions retain their own settings. The connection's Turbo56K cursor
command can address column 79 when the encoder is in 80-column mode. The
default for calls that have no connection context remains column 39.

Try a message longer than 40 characters and a TML position such as
`<AT x=70 y=5>`. Fixed artwork, raw screen dumps, manual line breaks and
templates with hard-coded coordinates still need an appropriate layout.
Use the C64's 40-column setting for those screens. If a large memory
download makes OmegaTerm release the 80-column workspace, reconnect before using
a new layout. The BBS negotiates once at login.

The patch was checked against the 0.61 source and exercised with the
assembled PRG over loopback TCP. The test used the server's connection,
PET64 wrapping and cursor functions with a small stand-in for the rest
of the BBS. No running server was modified.
