"""Exercise the embedded directory and its actual keyboard, IEC and UCI paths."""
import csv
import sys
import unittest

from machine import Bus, LABEL, PRG, ROM, ROOT, word
from test_uci import block
from test_wide import key
sys.path.insert(0,str(ROOT/'tools'))
import catalog

DEFAULT = catalog.build()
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

class TestDirectory(unittest.TestCase):
    def test_snapshot_and_disk(self):
        from d64 import DiskImage
        self.assertEqual(LABEL['catalog'], START)
        self.assertLessEqual(LABEL['directoryEnd'],START)
        self.assertEqual(PRG[2+START-0x801:2+0x8000-0x801],DEFAULT)
        with DiskImage(ROOT/'build/omegaterm.d64') as disk:
            self.assertEqual([(p.name,p.entry.file_type) for p in disk.iterdir()],
                             [(b'OMEGATERM','PRG')])
            with disk.path(b'OMEGATERM').open() as f:
                self.assertEqual(f.read(),PRG)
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
            b.put('directoryPage',page)
            b.put('entry',slot)
            b.call('recordPtr')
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
            self.assertEqual(b.get('directoryPage'),page)
            self.assertEqual(b.cpu.sp,b.get('savedSP'))
        self.assertFalse(b.cmdlog)

    @unittest.skipUnless(ROM, 'Screen layout needs the BASIC and KERNAL ROMs')
    def test_left_aligned_directory_on_every_page(self):
        b=Bus().boot()
        first=b.screen_lines()
        for page in range(32):
            with self.subTest(page=page+1):
                screen=b.screen_lines()
                self.assertEqual(screen[:2],first[:2])
                self.assertIn(f'PAGE {page+1:02d}/32',screen[2])
                self.assertEqual(screen[3:6],[' '*40]*3)
                for slot in range(5):
                    address,name=record(b,page*5+slot)
                    title=f'{slot+1} '+(name.decode() or '- EMPTY -')
                    row=6+slot*2
                    self.assertEqual(screen[row],title.ljust(40))
                    self.assertEqual(screen[row+1],('  '+address.decode()).ljust(40))
                self.assertEqual(screen[16:20],[' '*40]*4)
                self.assertEqual(screen[20:],first[20:])
            press(b,b'+')
        self.assertEqual(b.screen_lines(),first)

    @unittest.skipUnless(ROM, 'Screen layout needs the BASIC and KERNAL ROMs')
    def test_long_fields_and_prompts_clear_of_footer(self):
        b=Bus().boot()
        first=b.screen_lines()
        address=b'A'*24+b'.TEST:65535'
        name=b'B'*27
        press(b,b'\x865'+address+b'\r'+name+b'\r')
        edited=b.screen_lines()
        self.assertEqual(edited[14],('5 '+name.decode()).ljust(40))
        self.assertEqual(edited[15],(' '*2+address.decode()).ljust(40))
        self.assertEqual(edited[20:],first[20:])
        press(b,b'SNOTFOUND1234567\r')
        self.assertEqual(b.screen_lines()[20:],first[20:])
        press(b,b'\x85'+address+b'\x03')
        self.assertEqual(b.screen_lines(),edited)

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
        self.assertEqual(b.get('directoryPage'),match//5)
        b.keys.append(49+match%5)
        b.run('TerminalLoop')
        self.assertEqual(b.cmdlog[0],b'\x03\x07'+word(6400)+b'microtownbbs.com\0')
        key(b,0x8c)
        b.run('menuWait')
        self.assertEqual(b.get('directoryPage'),match//5)
        self.assertEqual(b.get('matchNo'),match)
        if ROM:
            screen=b.screen_lines()
            self.assertTrue(screen[1].startswith('By EMANUELE LAFACE'))
            row=6+2*(match%5)
            self.assertEqual(screen[row].rstrip(),f'{match%5+1} MICROTOWN')
            self.assertEqual(screen[row+1].rstrip(),'  MICROTOWNBBS.COM:6400')
        self.assertEqual(b.ram[START:0x8000],DEFAULT)
        press(b,b'SNOMATCH999\r')
        self.assertEqual(b.get('directoryPage'),match//5)
        if ROM:
            self.assertIn('NO MATCH',b.screen_lines()[17])

    def test_edit_last_slot_cancel_and_clear(self):
        b=Bus().boot()
        press(b,b'-')
        press(b,b'\x865EXAMPLE.TEST:1234\rMY BOARD\r')
        self.assertEqual(record(b,159),(b'EXAMPLE.TEST:1234',b'MY BOARD'))
        press(b,b'\x865BAD.HOST:99\rCANCEL\x03')
        self.assertEqual(record(b,159),(b'EXAMPLE.TEST:1234',b'MY BOARD'))
        press(b,b'\x865CHANGE.TEST:4321\r\r')
        self.assertEqual(record(b,159),(b'CHANGE.TEST:4321',b'MY BOARD'))
        press(b,b'\x865\r')
        self.assertEqual(record(b,159),(b'',b''))
        self.assertEqual(b.ram[START:0x8000],DEFAULT)

    def test_temporary_entry_survives_wide_connection_until_reload(self):
        b=Bus().boot()
        press(b,b'-')
        press(b,b'\x865SITE159.TEST:160\rTEMPORARY\r')
        press(b,b'C')
        b.keys.append(ord('5'))
        b.run('TerminalLoop')
        self.assertEqual(b.cmdlog[0],b'\x03\x07'+word(160)+b'site159.test\0')
        b.feed(b'\xff\xa4\x01\xfe')
        self.assertEqual(b.tx,b'\x02P\x19')
        key(b,0x8c)
        b.run('menuWait')
        self.assertEqual(record(b,159),(b'SITE159.TEST:160',b'TEMPORARY'))
        self.assertEqual(b.file_calls,[])
        self.assertEqual(Bus().boot().ram[START:0x8000],DEFAULT)

    def test_directory_never_opens_files(self):
        b=Bus()
        b.fakeDrive=True
        b.boot()
        for k in (b'L', b'D', b'\x87', b'\x88', b'+', b'-', b'SOMEGA\r', b'N'):
            press(b,k)
        self.assertFalse(b.file_calls)
        self.assertFalse(b.cmdlog)
        self.assertEqual(b.ram[START:0x8000],DEFAULT)
        self.assertEqual(b.get('directoryPage'),0)

    def test_wide_memory_only_keeps_directory(self):
        b=Bus().boot()
        press(b,b'C')
        b.connect()
        b.feed(block(0x8000,b'ABCDE'))
        self.assertFalse(b.get('directoryReleased'))
        self.assertEqual(b.get('columns'),0x40)
        key(b,0x8c)
        b.run('menuWait')
        if ROM:
            self.assertIn('RELOAD FOR 80',b.screen_lines()[23])
        press(b,b'SMICROTOWN\r')
        self.assertEqual(record(b,b.get('matchNo'))[1],b'MICROTOWN')
        self.assertEqual(b.ram[START:0x8000],DEFAULT)
        self.assertEqual(b.ram[0x8000:0x8005],b'ABCDE')

    def test_transfer_safely_retires_optional_directory(self):
        b=Bus().boot().connect()
        start=LABEL['directoryBase']
        b.feed(block(start-2,b'AB'))
        self.assertFalse(b.get('directoryReleased'))
        data=bytes((n*17)&255 for n in range(0x8000-start))
        b.feed(block(start,data))
        self.assertTrue(b.get('directoryReleased'))
        key(b,0x8c)
        b.run('menuWait')
        self.assertEqual(b.ram[start:0x8000],data)
        if ROM:
            self.assertIn('RELOAD OMEGATERM',b.screen_lines()[3])
            self.assertEqual(b.screen_lines()[21].split(),['F1','CONNECT'])
        for k in (b'1',b'5',b'\x86',b'L',b'\x87',b'\x88',b'D',b'S',b'P'):
            press(b,k)
        self.assertFalse(b.file_calls)
        self.assertEqual(b.ram[start:0x8000],data)
        b.keys.append(13)
        b.run('TerminalLoop')
        self.assertEqual(b.cmdlog[0],b.cmdlog[-1])
