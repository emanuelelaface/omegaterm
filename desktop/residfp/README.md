# OmegaTerm Desktop and reSIDfp

OmegaTerm uses the reSIDfp 1.3.1 core from libsidplayfp for PAL 8580 register streams. Credits include Dag Lem, Antti Lankila and Leandro Nini. The upstream archive retains the individual copyright notices. See COPYING for the GNU GPL version 2. This component is GPL-2.0-or-later. LLVM and WASI runtime notices are included alongside it.

[Original source archive](https://deb.debian.org/debian/pool/main/libr/libresidfp/libresidfp_1.3.1.orig.tar.gz) bundled verbatim as libresidfp-1.3.1.tar.gz. SHA-256 is `077f809b5215d4bd7bf9223ee5efd6c5a065c450b3fb9de3de362a7ba6d16b80`.

## Rebuilding the WebAssembly module

The ready-to-use module is in ui/residfp-wasm.mjs. Running the app or packaging it requires no local SID libraries or compiler.

From desktop/ on Debian 13, with Python 3.12+ and the clang-19, lld-19, wasi-libc, libc++-19-dev-wasm32, libc++abi-19-dev-wasm32 and libclang-rt-19-dev-wasm32 packages installed, run

```sh
python3 residfp/build.py
npm test
```

CXX and WASI_SYSROOT default to clang++-19 and /usr. The build verifies the archive, extracts a temporary copy and configures it for single-threaded WebAssembly. It builds filter tables serially, removes mutexes and replaces unreachable invalid-enum exceptions with traps. bridge.cpp exports the reset, write and frame functions. WebAssembly has no access to the filesystem or network.

The terminal passes register changes at 50 Hz. The core runs at 985248 Hz with sinc resampling to 44100 Hz. Initializing register 24 to 15 matches the C64 player when the BBS omits initialization writes. Later volume changes, including zero, take precedence. Intra-frame write spacing is approximate.

The packaged app contains the renderer, main process and preload sources under Resources/app (resources/app on Windows). To reconstruct the desktop source tree, copy the app directory as desktop/, restore the files from residfp/desktop-build/ to desktop/ except desktop.py which belongs in ../tools/, and copy LICENSE and boards.csv to ../LICENSE and ../directory/boards.csv. Follow the main desktop README to package the app.
