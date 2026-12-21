"""Exercise the compiled phone book and its actual keyboard, IEC and UCI paths."""
import csv
from collections import deque
from pathlib import Path
import sys
import unittest

from machine import Bus, LABEL, PRG, ROM, ROOT, word
from test_uci import block
from test_wide import key
sys.path.insert(0,str(ROOT/'tools'))
import book

DEFAULT = book.build()
START = 0x5800

def press(b,keys,limit=1_500_000):
    b.keys.extend(keys)
    b.cpu.step()
    b.run('menuWait',limit=limit)
    assert not b.keys

def record(b,index):
    off=START+index*64
    return tuple(bytes(field).split(b'\0')[0] for field in
                 (b.ram[off:off+36], b.ram[off+36:off+64]))

def load(b,data,keys=b'\x88'):
    b.diskread=deque(data)
    press(b,keys,limit=2_000_000)

class TestDirectory(unittest.TestCase):
    def test_snapshot_and_disk(self):
        from d64 import DiskImage
        self.assertEqual(LABEL['catalog'], START)
        self.assertLessEqual(LABEL['directoryEnd'],START)
        self.assertEqual(PRG[2+START-0x801:2+0x8000-0x801],DEFAULT)
        self.assertEqual((ROOT/'build/OMEGA.BOOK').read_bytes(),DEFAULT)
        with DiskImage(ROOT/'build/omegaterm.d64') as disk:
            for name,data in [(b'OMEGATERM',PRG),(b'OMEGA.BOOK',DEFAULT)]:
                with disk.path(name).open() as f:
                    self.assertEqual(f.read(),data)
        with (ROOT/'directory/boards.csv').open() as f:
            rows=list(csv.DictReader(f))
        self.assertEqual(len(rows),len({r['address'] for r in rows}))
        self.assertEqual(len(rows),sum(int(bool(c)) for c in DEFAULT[::64]))
        self.assertEqual(len(DEFAULT),160*64)

    def test_every_populated_record_in_6510_dialer(self):
        b=Bus().boot()
        self.assertEqual(b.ram[START:0x8000],DEFAULT)
        seen=set()
        for i in range(160):
            page,slot=divmod(i,5)
            b.put('bookPage',page)
            b.put('entry',slot)
            b.call('pointEntry')
            self.assertEqual(b.ram[0xfb:0xfd],word(START+64*i))
            addr,name=record(b,i)
            if not addr:
                self.assertEqual(name,b'')
                continue
            self.assertTrue(name)
            self.assertNotIn(addr,seen)
            seen.add(addr)
            host,port=addr.split(b':')
            base=LABEL['line']
            b.ram[base:base+36]=addr.ljust(36,b'\0')
            b.call('parseLine')
            self.assertFalse(b.cpu.p&1,addr)
            self.assertEqual(b.mem('port',2),word(int(port)))
            self.assertEqual(b.mem('host',36).split(b'\0')[0],host.lower())
        self.assertEqual(len(seen),sum(bool(c) for c in DEFAULT[::64]))
        self.assertFalse(b.cmdlog)

    def test_pages_groups_and_wrap(self):
        b=Bus().boot()
        for k,page in [(b'-',31),(b'+',0),(b' ',2),(b' ',17),(b' ',19),
                       (b' ',22),(b' ',25),(b' ',0),(b'P',25),(b'\x13',0),
                       (b'\x1d',1),(b'\x9d',0)]:
            press(b,k)
            self.assertEqual(b.get('bookPage'),page)
            self.assertEqual(b.cpu.sp,b.get('savedSP'))
        self.assertFalse(b.cmdlog)

    def test_find_next_select_disconnect(self):
        b=Bus().boot()
        press(b,b'SCIB.DYNDNS.ORG\r')
        first=b.get('matchNo')
        self.assertEqual(record(b,first)[0],b'CIB.DYNDNS.ORG:6400')
        press(b,b'N')
        self.assertEqual(record(b,b.get('matchNo'))[0],b'CIB.DYNDNS.ORG:6401')
        press(b,b'SMICROTOWN\r')
        match=b.get('matchNo')
        self.assertEqual(record(b,match)[1],b'MICROTOWN')
        self.assertEqual(b.get('bookPage'),match//5)
        b.keys.append(49+match%5)
        b.run('TerminalLoop')
        self.assertEqual(b.cmdlog[0],b'\x03\x07'+word(6400)+b'microtownbbs.com\0')
        key(b,0x8c)
        b.run('menuWait')
        self.assertEqual(b.get('bookPage'),match//5)
        self.assertEqual(b.get('matchNo'),match)
        self.assertEqual(b.ram[START:0x8000],DEFAULT)
        press(b,b'SNOMATCH999\r')
        self.assertEqual(b.get('bookPage'),match//5)
        if ROM:
            self.assertIn('NO MATCH',b.screen_lines()[19])

    def test_edit_last_slot_cancel_and_clear(self):
        b=Bus().boot()
        press(b,b'-')
        press(b,b'\x865EXAMPLE.TEST:1234\rMY BOARD\r')
        self.assertEqual(record(b,159),(b'EXAMPLE.TEST:1234',b'MY BOARD'))
        press(b,b'\x865BAD.HOST:99\rCANCEL\x03')
        self.assertEqual(record(b,159),(b'EXAMPLE.TEST:1234',b'MY BOARD'))
        press(b,b'\x865CHANGE.TEST:4321\r\r')
        self.assertEqual(record(b,159),(b'CHANGE.TEST:4321',b'MY BOARD'))
        load(b,DEFAULT,b'\x88N')
        self.assertEqual(b.get('bookDirty'),1)
        self.assertEqual(record(b,159)[1],b'MY BOARD')
        press(b,b'\x865\r')
        self.assertEqual(record(b,159),(b'',b''))
        self.assertEqual(b.ram[START:0x8000],DEFAULT)

    def test_all_slots_on_disk_and_later_wide_mode(self):
        b=Bus().boot()
        for i in range(160):
            n=START+64*i
            b.ram[n:n+64]=(f'SITE{i}.TEST:{i+1}'.encode().ljust(36,b'\0')+
                         f'USER {i}'.encode().ljust(28,b'\0'))
        expected=bytes(b.ram[START:0x8000])
        press(b,b'\x87')
        self.assertEqual(b.disk,expected)
        b.ram[START:0x8000]=DEFAULT
        load(b,expected)
        self.assertEqual(b.ram[START:0x8000],expected)
        press(b,b'C')
        press(b,b'-')
        b.keys.append(ord('5'))
        b.run('TerminalLoop')
        self.assertEqual(b.cmdlog[0],b'\x03\x07'+word(160)+b'site159.test\0')
        b.feed(b'\xff\xa4\x01\xfe')
        self.assertEqual(b.tx,b'\x02P\x19')

    def test_invalid_load_is_atomic(self):
        b=Bus().boot()
        for bad in [DEFAULT[:500],DEFAULT+b'\0',DEFAULT[:36]+b'\x93'+DEFAULT[37:],
                    DEFAULT[:35]+b'X'+DEFAULT[36:],DEFAULT[:-64]+b'END:70000'.ljust(64,b'\0')]:
            b.ram[START:START+3]=b'XYZ'
            before=bytes(b.ram[START:0x8000])
            load(b,bad)
            self.assertEqual(b.ram[START:0x8000],before)
            self.assertEqual(b.ram[1]&7,7)
            if ROM:
                self.assertIn('DISK ERROR',b.screen_lines()[19])

    def test_transfer_safely_retires_optional_directory(self):
        b=Bus().boot().connect()
        start=LABEL['directoryBase']
        b.feed(block(start-2,b'AB'))
        self.assertFalse(b.get('bookReleased'))
        data=bytes((n*17)&255 for n in range(0x8000-start))
        b.feed(block(start,data))
        self.assertTrue(b.get('bookReleased'))
        key(b,0x8c)
        b.run('menuWait')
        self.assertEqual(b.ram[start:0x8000],data)
        if ROM:
            self.assertIn('RELOAD FOR FULL DIRECTORY',b.screen_lines()[3])
        b.keys.append(13)
        b.run('TerminalLoop')
        self.assertEqual(b.cmdlog[0],b.cmdlog[-1])
