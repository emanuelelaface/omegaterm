#!/usr/bin/env python3
"""Validate the offline CSV and return the directory bytes for the D64."""
import csv
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
# In the order of source/directory.asm
GROUPS = 'RetroBBS', 'C64', 'Other', 'Amiga', 'Issues', 'Personal'
SLOTS, SIZE = 160, 64
PAGE = 5 * SIZE

def build(source=ROOT/'directory'/'boards.csv'):
    records = {name:b'' for name in GROUPS}
    seen = set()
    with Path(source).open(encoding='utf-8-sig',newline='') as f:
        for i,row in enumerate(csv.DictReader(f),2):
            group = row['group']
            name = row['name'].strip().upper()
            address = row['address'].strip().upper()
            host,sep,port = address.partition(':')
            if not (re.fullmatch(r'[A-Z0-9.-]+',host) and sep and re.fullmatch('[0-9]{1,5}',port)
                    and 1 <= int(port) <= 65535 and len(address) <= 35):
                raise ValueError(f'Row {i} has an invalid endpoint {address!r}')
            if not re.fullmatch(r"[A-Z0-9 .&'()+/!_-]{1,27}",name):
                raise ValueError(f'Row {i} has an invalid display name {name!r}')
            if address in seen:
                raise ValueError(f'Duplicate address on row {i}')
            seen.add(address)
            if group not in records:
                raise ValueError(f'Unknown group on row {i}')
            records[group] += address.encode('ascii').ljust(36,b'\0') + name.encode('ascii').ljust(28,b'\0')
    # Each group takes the pages it needs, like in the web terminal. Personal
    # has all the others.
    data, pages = b'', []
    for name in GROUPS:
        data += bytes(-len(data) % PAGE)
        pages.append(len(data) // PAGE)
        data += records[name]
    # The last record stays empty. Its name field has one letter for each group
    # after the first, the page where it begins: see source/book_disk.asm.
    space = (SLOTS - 1) * SIZE
    if len(data) > space:
        raise ValueError(f'{len(seen)} entries need more than {SLOTS * SIZE // PAGE} pages')
    return data.ljust(space + 36,b'\0') + bytes(64 + n for n in pages[1:]).ljust(28,b'\0')
