#!/usr/bin/env python3
"""Build a fresh D64 and verify each file against the release inputs."""
from pathlib import Path
from tempfile import TemporaryDirectory
from d64 import DiskImage

root = Path(__file__).resolve().parents[1]
folder = root/'build'
prg = (folder/'omegaterm.prg').read_bytes()
book = (folder/'OMEGA.BOOK').read_bytes()
assert prg[2+0x5800-0x801:2+0x8000-0x801] == book
contents = [(b'OMEGATERM','PRG',prg),(b'OMEGA.BOOK','SEQ',book)]
with TemporaryDirectory(dir=folder) as temp:
    temp_path = Path(temp)/'omegaterm.d64'
    DiskImage.create('d64',temp_path,b'OMEGATERM 1.0',b'64')
    with DiskImage(temp_path,mode='w') as image:
        for name,kind,data in contents:
            with image.path(name).open('wb',ftype=kind) as f:
                f.write(data)
    with DiskImage(temp_path) as image:
        print(*image.directory(),sep='\n')
        for name,_,data in contents:
            with image.path(name).open() as f:
                if f.read() != data:
                    raise RuntimeError(f'Disk verification failed for {name!r}')
    temp_path.replace(folder/'omegaterm.d64')
