#!/usr/bin/env python3
"""Build standalone desktop ZIPs. Keep the unpacked runtime outside build/."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shutil
import stat
import struct
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / 'desktop'
OUTPUT = ROOT / 'build'
META = json.loads((APP / 'package.json').read_text())
TARGETS = {'Windows-x64': 'win32-x64', 'macOS-arm64': 'darwin-arm64',
           'macOS-x64': 'darwin-x64'}


def runtime(work, platform, arch):
    version = META['devDependencies']['electron']
    filename = f'electron-v{version}-{platform}-{arch}.zip'
    # The npm lockfile authenticates the Electron package with the checksums.
    hashes = json.loads((APP / 'node_modules/electron/checksums.json').read_text())
    if os.getenv('ELECTRON_ZIP_DIR'):
        source = Path(os.environ['ELECTRON_ZIP_DIR']).resolve() / filename
    else:
        source = work / filename
        url = f'https://github.com/electron/electron/releases/download/v{version}/{filename}'
        subprocess.run(['curl', '-fsSL', '--retry', '3', '-o', str(source), url], check=True)
    digest = hashlib.sha256()
    with source.open('rb') as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b''):
            digest.update(chunk)
    if digest.hexdigest() != hashes[filename]:
        raise ValueError(f'Checksum mismatch for {filename}')
    dest = work / 'runtime'
    if platform == 'darwin':
        # zipfile.extractall does not preserve framework links or execute bits.
        subprocess.run(['unzip', '-q', str(source), '-d', str(dest)], check=True)
    else:
        with zipfile.ZipFile(source) as z:
            z.extractall(dest)
    return dest


def verify(archive, platform, arch):
    with zipfile.ZipFile(archive) as z:
        corrupt = z.testzip()
        if corrupt:
            raise ValueError(f'Corrupt member {corrupt}')
        if platform == 'darwin':
            contents = 'OmegaTerm.app/Contents/'
            main = contents + 'MacOS/OmegaTerm'
            info = plistlib.loads(z.read(contents + 'Info.plist'))
            if (info['CFBundleExecutable'] != 'OmegaTerm' or
                    info['CFBundleShortVersionString'] != META['version'] or
                    not z.getinfo(main).external_attr >> 16 & 0o111):
                raise ValueError('Invalid app bundle')
            link = contents + 'Frameworks/Electron Framework.framework/Versions/Current'
            if not stat.S_ISLNK(z.getinfo(link).external_attr >> 16):
                raise ValueError('Missing framework symlink')
            z.getinfo(contents + '_CodeSignature/CodeResources')
            with z.open(main) as f:
                magic, cpu = struct.unpack('<II', f.read(8))
            if magic != 0xfeedfacf or cpu != {'arm64': 0x100000c, 'x64': 0x1000007}[arch]:
                raise ValueError('Unexpected Mach-O architecture')
            app = contents + 'Resources/app/'
        else:
            with z.open('OmegaTerm.exe') as f:
                header = f.read(4096)
            pe = struct.unpack_from('<I', header, 60)[0]
            if header[:2] != b'MZ' or header[pe:pe+6] != b'PE\0\0\x64\x86':
                raise ValueError('Expected a 64-bit Windows executable')
            z.getinfo('ffmpeg.dll')
            z.getinfo('resources.pak')
            app = 'resources/app/'
        if json.loads(z.read(app + 'package.json'))['version'] != META['version']:
            raise ValueError('Unexpected application version')
        for path in ['main.cjs', 'network.cjs', 'preload.cjs', 'ui/protocol.mjs',
                     'ui/mucsufli.mjs', 'ui/screen.mjs', 'ui/index.html',
                     'ui/app.mjs', 'ui/audio.mjs', 'ui/mahoney.mjs', 'ui/residfp-wasm.mjs',
                     'residfp/COPYING', 'residfp/README.md', 'residfp/bridge.cpp',
                     'residfp/build.py', 'residfp/libresidfp-1.3.1.tar.gz']:
            if z.read(app + path) != (APP / path).read_bytes():
                raise ValueError(f'Incorrect application file {path}')
        if z.read(app + 'boards.csv') != (ROOT / 'directory/boards.csv').read_bytes():
            raise ValueError('Incorrect desktop directory')


def build(target):
    platform, arch = TARGETS[target].split('-')
    if platform == 'darwin' and os.name == 'nt':
        raise RuntimeError('Build macOS targets on macOS or Linux to retain framework links')
    name = f"OmegaTerm-{META['version']}-{target}.zip"
    OUTPUT.mkdir(exist_ok=True)
    print(f'Building {name}', flush=True)
    cache = ROOT / '.obj'
    cache.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=cache) as temp:
        work = Path(temp)
        src = runtime(work, platform, arch)
        subprocess.run(['node', 'pack.mjs', str(src), platform, arch], cwd=APP,
                       env=dict(os.environ, OMEGATERM_PACK_ROOT=str(work)), check=True)
        bundle = work / ('OmegaTerm-' + TARGETS[target])
        archive = work / name
        if platform == 'darwin':
            if sys.platform == 'darwin':
                subprocess.run(['codesign', '--verify', '--deep', '--strict',
                                str(bundle / 'OmegaTerm.app')], check=True)
            subprocess.run(['zip', '-qry', str(archive), '.'], cwd=bundle, check=True)
        else:
            shutil.make_archive(str(archive.with_suffix('')), 'zip', bundle)
        verify(archive, platform, arch)
        archive.replace(OUTPUT / name)
    print(f'Checked build/{name}', flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('targets', nargs='*', metavar='TARGET',
                        help='One or more of ' + ', '.join(TARGETS) + ' (default: all)')
    args = parser.parse_args()
    for target in args.targets or TARGETS:
        if target not in TARGETS:
            parser.error(f'Unknown target {target!r}')
        build(target)
