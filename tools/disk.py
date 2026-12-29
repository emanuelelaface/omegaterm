#!/usr/bin/env python3
"""Build a D64 with an independent PRG and a reloadable SEQ directory."""
from pathlib import Path
from tempfile import TemporaryDirectory
from d64 import DiskImage
import catalog

folder = Path(__file__).resolve().parents[1] / 'build'
prg = (folder/'omegaterm.prg').read_bytes()
book = (folder/'OMEGA.BOOK').read_bytes()
if book != catalog.build() or len(book) != catalog.SLOTS * catalog.SIZE:
    raise ValueError('Rebuild OMEGA.BOOK from the current directory CSV')
if book in prg:
    raise ValueError('Standalone PRG contains an embedded BBS directory')
contents = [(b'OMEGATERM','PRG',prg), (b'OMEGA.BOOK','SEQ',book)]
with TemporaryDirectory(dir=folder) as temp:
    temp_path = Path(temp)/'omegaterm.d64'
    DiskImage.create('d64',temp_path,b'OMEGATERM MUC',b'64')
    with DiskImage(temp_path,mode='w') as image:
        for name,kind,data in contents:
            with image.path(name).open('wb',ftype=kind) as f:
                f.write(data)
    with DiskImage(temp_path) as image:
        print(*image.directory(),sep='\n')
        if [(p.name,p.entry.file_type) for p in image.iterdir()] != [(n,t) for n,t,_ in contents]:
            raise RuntimeError('Unexpected disk directory')
        for name,_,data in contents:
            with image.path(name).open() as f:
                if f.read() != data:
                    raise RuntimeError(f'File on disk differs from the build: {name!r}')
    temp_path.replace(folder/'omegaterm.d64')
