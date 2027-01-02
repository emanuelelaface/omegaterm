"""Integration tests for the actual R4 6510 program, from dialer to UCI."""
import unittest
import random
import re
from machine import Bus, LABEL, ROM, ROOT, word, u16
from test_uci import ID, block, diskblock

DIM = b'\xff\xa4\x01\xfe'
POS = b'\xff\xb4\xfe'
WHO = b'\xff\xa2\xfe'
TEXT = b'\xff\x90\0\x06\0\xfe'
WIDE = bytes((2,80,25))
NATIVE = bytes((2,40,25))
# The font with capitals and graphics, as the serial programs carry it
UPPER = bytes(int(v,16) for v in re.findall(r'\$(\w\w)',(ROOT/'source/font_upper.asm').read_text()))

def upper(b):
    return bytes(b.ram[LABEL['wideUpper']:LABEL['wideUpper']+1024])

def at(x,y):
    return bytes([255,176,x,y])

def key(b,k):
    b.ram[0xc6] = 1
    b.ram[0x277] = k

def toggle(b):
    b.keys.append(ord('C'))
    b.run('Redraw')
    b.run('menuWait')
    return b

def wide(drive=False):
    b = Bus()
    b.fakeDrive = drive
    return toggle(b.boot()).connect()

def codes(b,row=0,n=1):
    return bytes(b.ram[0x8800+80*row:0x8800+80*(row+n)])

def image(b,row=0,n=25):
    return bytes(b.ram[0xa000+320*row:0xa000+320*(row+n)])

def rasterize(b):
    base = b.get('wCase')*256
    assert base in (LABEL['wideMixed'],LABEL['wideUpper'])
    def glyph(c,y):
        return b.ram[base+(c&127)+128*y] ^ (255 if c>127 else 0)
    text = bytearray(codes(b,0,25))
    text[80*b.ram[0xd6]+b.ram[0xd3]] ^= b.get("wLit")
    return bytes((glyph(l,y)&240)|(glyph(r,y)&15)
                 for l,r in zip(text[::2],text[1::2]) for y in range(8))

class TestWide(unittest.TestCase):
    def assertWide(self,b):
        self.assertEqual(b.ram[1]&7,7)
        self.assertEqual(b.io[0xd00]&3,1)
        self.assertEqual(b.io[0x11]&0x7f,59)
        self.assertEqual(b.io[0x18]&0xf8,24)
        self.assertEqual(b.io[0x16]&24,8)
        self.assertEqual(b.get('columns'),128)
        self.assertEqual(b.get('connected'),1)
        self.assertEqual(image(b),rasterize(b))

    def test_select_disconnect_redial_and_native(self):
        b=Bus().boot()
        self.assertEqual(b.get('columns'),0)
        if ROM:
            self.assertEqual(b.screen_lines()[23].split()[:3],['C','COLUMNS','40'])
        toggle(b)
        if ROM:
            self.assertEqual(b.screen_lines()[23].split()[:3],['C','COLUMNS','80'])
        b.connect().feed(WHO+DIM,[0,1,1,2,1])
        self.assertEqual(b.tx,ID+WIDE)
        self.assertWide(b)
        key(b,0x8c)
        b.run('menuWait')
        self.assertEqual(b.io[0xd00]&3,3)
        self.assertEqual(b.get('columns'),128)
        b.keys.append(13)
        b.run('TerminalLoop')
        b.feed(DIM)
        self.assertEqual(b.tx,ID+WIDE+WIDE)
        key(b,0x8c)
        b.run('menuWait')
        toggle(b).connect().feed(b'X'*41+DIM+POS)
        self.assertEqual(b.tx[-5:],NATIVE+b'\x01\x01')
        self.assertEqual(b.ram[1024:1065],bytes([24])*41)

    def test_font_wrap_edit_and_clamp(self):
        b=wide()
        b.feed(b'ABC'+POS)
        self.assertEqual(image(b)[:8],bytes.fromhex('0808086c2aaa6c00'))
        b.feed(at(79,0)+POS+b'X'+POS+bytes([157])+POS+bytes([29])+POS)
        self.assertEqual(b.tx,bytes([3,0,79,0,0,1,79,0,0,1]))
        b.feed(at(255,255)+POS)
        self.assertEqual(b.tx[-2:],bytes([79,24]))
        b.feed(b'\x93ABCD'+at(2,0)+b'\x94Z'+POS)
        self.assertEqual(codes(b)[:6],b'\x01\x02\x1a\x03\x04 ')
        b.feed(b'\x14'+POS)
        self.assertEqual(codes(b)[:6],b'\x01\x02\x03\x04  ')
        self.assertEqual(b.tx[-2:],bytes([2,0]))
        b.feed(at(0,1)+b'\x14'+POS)
        self.assertEqual(b.tx[-2:],bytes([79,0]))
        b.feed(b'\x13\x91\x9d\x14'+POS)
        self.assertEqual(b.tx[-2:],bytes(2))
        self.assertWide(b)

    def test_printable_ranges_and_bursts(self):
        b=wide()
        rng=random.Random(80)
        chars = list(range(32,128))+list(range(160,254))
        def code(c):
            return c&63 if c<96 else c&95 if c<128 else c^192 if c<192 else c^128
        burst=bytes(chars)*2+bytes(rng.choice(chars) for _ in range(501))
        for case in (14,142):
            data=bytes((19,case,18))+burst+b'\x92'+burst+POS
            b.feed(data,[rng.choice((0,1,7,17,99,344,892)) for _ in range(25)],limit=2_000_000)
            self.assertEqual(b.tx[-2:],bytes((2,22)))
            plain=bytes(map(code,burst))
            self.assertEqual(codes(b,0,25)[:len(burst)*2],bytes(c|128 for c in plain)+plain)
            self.assertWide(b)
        b.feed(b'\x0e')
        self.assertWide(b)

    def test_color_and_visibility(self):
        b=wide()
        b.feed(b'\xff\xb7\x0eAB\xff\xb7\x01C\x12D\x92 E')
        self.assertEqual(b.ram[0x8400:0x8403],bytes((224,16,16)))
        self.assertEqual(codes(b)[:6],bytes([1,2,3,132,32,5]))
        b.feed(b'\xff\x90\x00\x03\x06\xfe')
        self.assertEqual(b.ram[0x8400:0x8403],bytes((230,22,22)))
        saved = image(b),b.ram[0x8400:0x87e8]
        b.run(lambda m:m.get('wLit')==128 and m.cpu.pc==LABEL['netRefill'])
        self.assertNotEqual(image(b),saved[0])
        b.feed(b'\xff\xb2\0\xfe')
        self.assertEqual((image(b),b.ram[0x8400:0x87e8]),saved)
        self.assertWide(b)

    def test_windows_scroll_and_fill(self):
        b=wide()
        for row in range(25):
            b.feed(bytes([255,183,row%15+1,255,177,row,128+row,254]))
        self.assertWide(b)
        b.feed(b'\xff\xb5\x05\x13\xfe'+at(65,13)+POS)
        self.assertEqual(b.tx[-2:],bytes([65,13]))
        for delta in (1,3,-2,-1,0,14,-14,16,-128,127):
            before=[(codes(b,y),image(b,y,1),b.ram[0x8400+40*y:0x8400+40*(y+1)]) for y in range(25)]
            b.feed(bytes([255,182,delta&255,254])+POS)
            self.assertEqual(b.tx[-2:],bytes([65,13]))
            for y in range(25):
                src=y+delta if 5<=y<=19 else y
                if 5<=y<=19 and not 5<=src<=19:
                    self.assertEqual(codes(b,y),b' '*80)
                else:
                    self.assertEqual((codes(b,y),image(b,y,1),b.ram[0x8400+40*y:0x8400+40*(y+1)]),before[src])
            self.assertWide(b)
        b.feed(at(255,255)+b'Z'+POS)
        self.assertEqual(b.tx[-2:],bytes((0,14)))
        self.assertEqual(codes(b,18)[79],26)
        b.feed(b'\xff\xb5\x08\x08\xfe'+b'Z'*80+POS)
        self.assertEqual(codes(b,8),b' '*80)
        b.feed(b'\xff\xb5\x18\x18\xfe'+b'Z'*81+POS)
        self.assertEqual(b.get('WTOP'),24)
        self.assertEqual(codes(b,24),bytes([26])+b' '*79)
        self.assertEqual(b.tx[-2:],bytes((1,0)))
        self.assertWide(b)

    def test_image_and_graphics_roundtrip(self):
        b=wide()
        b.feed(b'TEXT BEFORE IMAGE'+at(70,13)+b'HI')
        original=image(b)
        bitmap=bytes(range(256))*31+bytes(range(64))
        b.feed(block(8192,bitmap)+block(1024,b'\x12'*1000)+block(0xd800,b'\x0d'*1000)
               +b'\xff\x92\0\x06\x04\xfe'+DIM,[1,5,17,99,0,3,892])
        self.assertEqual(b.tx,WIDE)
        self.assertEqual(b.io[0xd00]&3,3)
        self.assertEqual(b.io[0x16],24)
        self.assertEqual(b.ram[8192:8192+8000],bitmap)
        self.assertEqual(b.ram[1024:2024],b'\x12'*1000)
        self.assertEqual(image(b),original)
        b.feed(TEXT+POS)
        self.assertEqual(b.tx[-2:],bytes((72,13)))
        self.assertWide(b)
        b.feed(b'\xff\x91\0\x03\x98\x9a\x01'+word(0)+word(0)+b'\xfe')
        self.assertEqual(b.io[0xd00]&3,3)
        self.assertEqual(b.ram[8192],128)
        b.feed(TEXT)
        self.assertEqual(image(b),original)
        self.assertWide(b)

    @unittest.skipUnless(ROM,'KERNAL raster interrupt')
    def test_split_banks(self):
        b=wide()
        b.raster=True
        b.feed(b'\xff\xb3\x8a\x26\xfe')
        b.run(lambda m:m.cpu.pc==LABEL['IdleLoop'] and m.io[0xd00]&3==3)
        self.assertEqual(b.io[0x16],24)
        b.run(lambda m:m.cpu.pc==LABEL['IdleLoop'] and m.io[0xd00]&3==1)
        self.assertEqual(b.io[0x16]&24,8)
        b.feed(b'\x93'+b'X'*78+POS)
        self.assertEqual(b.tx,bytes([78,0]))
        self.assertEqual(codes(b,10),bytes([24])*78+b'  ')
        b.feed(b'\xff\xb3\0\0\xfe'+TEXT+b'\x13FULL')
        self.assertEqual(b.get('WTOP'),0)
        self.assertWide(b)

    def test_audio_disk_and_transfer(self):
        b=wide(True)
        b.feed(b'\xff\x83'+bytes([0x54])*1100+b'\0\xfe')
        self.assertEqual([x for t,x in b.samples],[4,5]*1100)
        b.feed(b'\xff\x84'+b'\x05\0\0\0\1\x0a\xff'*4+b'\0')
        self.assertWide(b)
        b.rx.extend(b'\xff\x86\xf0ABC\0')
        b.run('ConfirmDownload')
        self.assertEqual(b.io[0xd00]&3,3)
        self.assertEqual(b.io[0x11]&32,0)
        b.ram[0xc5]=0x19
        data=bytes(range(256))
        b.feed(diskblock(data)+bytes(6)+DIM+b'AFTER')
        self.assertEqual(b.disk,data)
        self.assertEqual(b.tx[-3:],WIDE)
        self.assertEqual(codes(b)[:5],bytes([1,6,20,5,18]))
        self.assertWide(b)

    def test_wide_ram_reused(self):
        b=wide()
        # The font with capitals is the first thing of the wide display
        end=LABEL['wideFirst']
        b.feed(block(end-8,b'12345678')+DIM)
        self.assertEqual(b.tx,WIDE)
        b.feed(b'\x8e')
        self.assertWide(b)
        payload=bytes(range(256))*65
        b.feed(block(0x7f00,payload)+DIM+WHO+b'HELLO'+POS)
        self.assertEqual(b.tx,WIDE+NATIVE+ID+b'\x05\x00')
        self.assertEqual(b.ram[0x7f00:0xc000],payload)
        self.assertEqual(b.get('columns'),64)
        self.assertEqual(b.io[0xd00]&3,3)
        key(b,0x8c)
        b.run('menuWait')
        toggle(b).connect().feed(DIM)
        self.assertEqual(b.tx[-3:],NATIVE)
        self.assertEqual(b.ram[0x7f00:0xc000],payload)

    def test_local_escape_stall_and_scroll(self):
        for start in ('wOneRow','netPush'):
            b=wide()
            b.feed(b'X'*74)
            if start=='wOneRow':
                b.rx.extend(at(78,24)+b'XY')
            else:
                b.stall=True
            b.run(start)
            b.cbm=b.f1=True
            b.run('menuWait',limit=280000)
            self.assertEqual(b.get('connected'),0)
            self.assertEqual(b.cpu.sp,b.get('savedSP'))
            self.assertEqual(b.ram[1]&7,7)
            self.assertEqual(b.io[0xd00]&3,3)
            self.assertEqual(b.io[0x11],27)
            self.assertEqual(b.cmdlog[-1],b'\x03\x09\x00')
            self.assertEqual(b.tx,b'')
            if ROM:
                self.assertIn('COLUMNS 80',b.screen_lines()[23])

    def test_exit_with_logical_column_above_40(self):
        b=wide()
        b.feed(b'C'*78)
        b.closed=True
        b.run('NetFailure')
        b.keys.append(13)
        b.run('menuWait')
        self.assertEqual(b.io[0xd00]&3,3)
        self.assertEqual(b.ram[1]&7,7)
        self.assertEqual(b.get('columns'),128)
        if ROM:
            self.assertIn('OMEGATERM',b.screen_lines()[0])
