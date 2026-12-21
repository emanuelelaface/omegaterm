#!/usr/bin/env python3
"""Build a C64 phone book from a small, auditable offline CSV."""
import csv
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
# These page boundaries also appear in source/directory.asm.
GROUPS = {'RetroBBS':(0,10), 'C64':(10,85), 'Other':(85,95),
          'Amiga':(95,110), 'Issues':(110,125), 'Personal':(125,160)}
SLOTS, SIZE = 160, 64

def build(source=ROOT/'directory'/'boards.csv'):
    data = bytearray(SLOTS * SIZE)
    free = {name:start for name,(start,_) in GROUPS.items()}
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
            if group not in free or free[group] >= GROUPS[group][1]:
                raise ValueError(f'Unknown or full group on row {i}')
            offset = free[group]*SIZE
            free[group] += 1
            data[offset:offset+SIZE] = address.encode('ascii').ljust(36,b'\0') + name.encode('ascii').ljust(28,b'\0')
    return bytes(data)

if __name__ == '__main__':
    data=build()
    (ROOT/'build').mkdir(exist_ok=True)
    (ROOT/'build'/'OMEGA.BOOK').write_bytes(data)
    print(f'{sum(bool(c) for c in data[::SIZE])} entries, {SLOTS} slots, {len(data)} bytes')
