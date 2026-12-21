#!/usr/bin/env python3
"""Build a one-program D64 and verify the embedded BBS directory."""
from pathlib import Path
from tempfile import TemporaryDirectory
from d64 import DiskImage
import catalog

folder = Path(__file__).resolve().parents[1] / 'build'
prg = (folder/'omegaterm.prg').read_bytes()
offset = 2 + 0x5800 - int.from_bytes(prg[:2], 'little')
data = catalog.build()
if prg[offset:offset+len(data)] != data:
    raise ValueError('Rebuild OmegaTerm with the current BBS directory')

with TemporaryDirectory(dir=folder) as temp:
    temp_path = Path(temp)/'omegaterm.d64'
    DiskImage.create('d64',temp_path,b'OMEGATERM 1.0',b'64')
    with DiskImage(temp_path,mode='w') as image:
        with image.path(b'OMEGATERM').open('wb',ftype='PRG') as f:
            f.write(prg)
    with DiskImage(temp_path) as image:
        print(*image.directory(),sep='\n')
        if [(p.name,p.entry.file_type) for p in image.iterdir()] != [(b'OMEGATERM','PRG')]:
            raise RuntimeError('Expected exactly one OMEGATERM program')
        with image.path(b'OMEGATERM').open() as f:
            if f.read() != prg:
                raise RuntimeError('Program bytes on disk differ from the build')
    temp_path.replace(folder/'omegaterm.d64')
