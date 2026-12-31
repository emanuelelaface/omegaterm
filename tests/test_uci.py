"""Regression tests. Execute the PRG itself, including its relocating loader."""
import binascii
import random
import unittest
from machine import Bus, LABEL, PRG, ROM, word, u16

ID = b'RTOMEGATERM 1.0 UCI   \x00\x08'

def block(address, payload):
    return b'\xff\x80'+word(address)+b'\x82'+word(len(payload))+payload+b'\xfe'

def diskblock(data):
    crc = binascii.crc_hqx(data, 0xffff)
    return len(data).to_bytes(2,'big') + crc.to_bytes(2,'big') + data

def fixture(drive=False):
    bus = Bus()
    bus.fakeDrive = drive
    return bus.boot().connect()

class TestUCI(unittest.TestCase):
    def test_loader_and_menu(self):
        b = Bus().boot()
        self.assertEqual(PRG[:2], word(0x801))
        self.assertEqual(PRG[7:12], b' 2062')
        self.assertEqual(b.ram[1]&7, 7)
        self.assertEqual(b.ram[0xc000], 0x4c)
        self.assertEqual(b.ram[0x801:0x803], bytes(2))
        self.assertEqual(b.mem('DRIVES',8), b'\xff'*8)
        self.assertEqual(b.file_calls, [])
        self.assertEqual(b.cmdlog, [])
        self.assertLessEqual(LABEL['ENDOFCODE'], 0xd000)
        self.assertLessEqual(LABEL['ENDSHADOW'],0xe000)
        self.assertLessEqual(LABEL['EXTRAEND'],LABEL['pcmRing'])
        if ROM:
            self.assertEqual(b.ram[1025:1034], bytes(128 | v for v in b'OMEGATERM'))

    @unittest.skipUnless(ROM, 'Menu rendering needs the BASIC and KERNAL ROMs')
    def test_english_dialer(self):
        b = Bus().boot()
        menu = b.screen_lines()
        self.assertIn('OMEGATERM', menu[0])
        self.assertEqual(b.io[0x18] & 0xfe, 0x16)
        self.assertEqual(b.ram[1064:1066], bytes([0x42,0x19]))
        self.assertEqual(menu[1].rstrip(), 'By EMANUELE LAFACE    TURBO56K 0.8 UCI')
        self.assertEqual(menu[2].split(), ['RETROBBS','PAGE','01/32'])
        self.assertEqual(menu[4].split(), ['F7','LOAD','OMEGA.BOOK','D','DRIVE','8'])
        self.assertEqual(menu[6], '1 - EMPTY -'.ljust(40))
        self.assertEqual(menu[7], ' '*40)
        self.assertEqual(menu[20].split(), ['+/-','PAGE','SPACE','GROUP','P','PERSONAL'])
        self.assertEqual(menu[21].split(), ['1-5','DIAL','F1','CONNECT','F3','EDIT','(RAM)'])
        self.assertEqual(menu[22].split(), ['S','FIND','N','NEXT','HOME','TOP'])
        self.assertEqual(menu[23].split(), ['C','COLUMNS','40','STOP','BASIC'])
        self.assertEqual(menu[24].split(), ['RETURN','REDIAL','C=+F1','MENU','/','HANG','UP'])
        b.keys.append(0x85)
        b.run('nextKey')
        prompt = b.screen_lines()
        self.assertIn('IP OR HOST:PORT', prompt[17])
        self.assertIn('STOP CANCELS', prompt[18])
        self.assertEqual(prompt[19].rstrip(), '>')
        b.openError = b'84,UNRESOLVED HOST'
        b.keys.extend(b'EXAMPLE.INVALID:6400\r')
        b.run('netConnect')
        b.run('menuWait')
        error = b.screen_lines()
        self.assertEqual(error[18].rstrip(), 'UCI ERROR 84 - HOST NOT FOUND')
        self.assertEqual(error[19].rstrip(), 'F1  TRY AGAIN WITH IP:PORT')
        self.assertEqual(error[17].rstrip(), 'EXAMPLE.INVALID:6400')
        for screen in (prompt,error):
            self.assertEqual(screen[:17],menu[:17])
            self.assertEqual(screen[20:],menu[20:])

    def test_input(self):
        b = Bus().boot()
        for addr, port in [(b'A',6400),(b'192.168.10.2:1',1),(b'RETRO-BBS.NET:65535',65535),
                           (b'BBS:0',0),(b':9',0),(b'',0),(b'BBS:',0),(b'A:6:0',0),
                           (b'T:65536',0),(b'T:65535999',0),(b'S:NON',0),(b'B AD',0)]:
            with self.subTest(addr=addr):
                start = LABEL['line']
                b.ram[start:start+36] = addr.ljust(36,b'\0')
                b.call('parseLine')
                self.assertEqual(b.cpu.p & 1, int(port == 0))
                if port:
                    self.assertEqual(u16(b.mem('port',2)),port)
                    self.assertEqual(b.mem('host',36).split(b'\0')[0],addr.split(b':')[0].lower())

    def test_atd_endpoint_and_redial(self):
        endpoint = b'192.0.2.200:6400'
        expected = b'\x03\x07'+word(6400)+b'192.0.2.200\0'
        for prefix in (b'',b'ATD',b'ATDT',b'ATDP',b'  ATD  '):
            with self.subTest(prefix=prefix):
                b = Bus().boot().connect(prefix+endpoint+b' ')
                self.assertEqual(b.cmdlog, [expected])
                self.assertEqual(b.mem('lastSaved',36), endpoint.ljust(36,b'\0'))
                b.ram[0xc6] = 1
                b.ram[0x277] = 0x8c
                b.run('menuWait')
                b.keys.append(13)
                b.run('TerminalLoop')
                self.assertEqual(b.cmdlog[-1], expected)

    def test_atd_dns_and_directory(self):
        b=Bus().boot()
        b.keys.extend(b'\x861ATD BBS.EXAMPLE:6401\rEXAMPLE\r')
        b.run('edit')
        b.run('menuWait')
        self.assertEqual(b.mem('catalog',36),b'BBS.EXAMPLE:6401'.ljust(36,b'\0'))
        b.keys.append(49)
        b.run('TerminalLoop')
        self.assertEqual(b.cmdlog[0], b'\x03\x07'+word(6401)+b'bbs.example\0')
        b=Bus().boot().connect(b'ATD1.EXAMPLE.NET:23')
        self.assertEqual(b.cmdlog[0], b'\x03\x07'+word(23)+b'atd1.example.net\0')

    def test_id_and_negotiation(self):
        b = fixture()
        b.feed(b'\xff\xa2\xfe\xff\xa3\x82\xfe\xff\xa3\x83\xa3\x85\xa3\xff\xfe'
               +b'\xff'+b''.join(bytes([0xa4,n]) for n in range(8))+b'\xfe', [0,1,1,2,0,1,3,7])
        self.assertEqual(b.cmdlog[0], b'\x03\x07\0\x19bbs.test\0')
        expected = ID + bytes([2,0,25,128, 1,0, 2,40,25, 1,0, 2,64,0, 2,0,0, 1,128, 2,0,17, 0])
        self.assertEqual(b.tx,expected)
        self.assertIn(b'\x03\x11\0'+ID,b.cmdlog)
        self.assertEqual(b.get('connected'),1)

    def test_partial_and_legacy_writes(self):
        b = Bus().boot()
        b.handle = 7
        b.connect(b'HOST')
        b.sendmax = 3
        b.feed(b'\xff\xa2\xfe')
        self.assertEqual(b.tx, ID)
        self.assertEqual(sum(c[1]==17 for c in b.cmdlog),8)
        b.legacy = True
        b.feed(b'\xff\xa4\x02\xfe')
        self.assertEqual(b.tx, ID+b'\x01\0')

    def test_short_reads_and_lengths(self):
        b = fixture()
        rng = random.Random(64)
        for n in [0,1,15,16,17,95,96,97,125,240,255,256,257,511,512,768,891,892,893,1000,8000,40000]:
            payload = rng.randbytes(n)
            base = 0x20f9
            b.feed(block(base,payload)+b'\xff\xa3\x80\xfe', [1,0,2,0,1,1,2,n] if n else [])
            self.assertEqual(b.ram[base:base+n],payload,n)
            self.assertEqual(b.tx[-1],2)
        self.assertIn(b'\x03\x10\0\x7c\x03',b.cmdlog)

    def test_block_coalescing(self):
        b = fixture()
        data = bytes(range(256))*3
        b.feed(block(0x3000,data)+block(0x1234,b'\x00\xff\xfe')+b'\xff\xa2\xfe')
        self.assertEqual(b.ram[0x3000:0x3300],data)
        self.assertEqual(b.ram[0x1234:0x1237],b'\x00\xff\xfe')
        self.assertEqual(b.tx,ID)
        self.assertEqual(sum(c[1]==16 for c in b.cmdlog),1)

    def test_retro_bbs_picture_and_basic(self):
        b = fixture()
        b.ram[0x2000:0x4000] = bytes([0xaa])*8192
        bitmap = bytes(range(256))*31 + bytes(64)
        cols = bytes(n%16 for n in range(1000))
        data = b'\xff\xb2\0\x81\x10\x82'+word(8000)+bitmap
        data += b'\x81\x20\x82'+word(1000)+cols
        data += b'\x81\0\x82'+word(1000)+b'\x12'*1000+b'\x92\0\x06\x0f\xfe'
        b.feed(data,[2,6,78,100,800,0,892,781,0,3,1])
        self.assertEqual(b.io[0x800:0xbe8],cols)
        self.assertEqual(b.ram[0x400:0x7e8], b'\x12'*1000)
        self.assertEqual(b.ram[0x2000:0x3f40], bitmap)
        self.assertEqual(b.io[0x21],15)
        prg = bytes(range(256))*21
        b.feed(block(0x801,prg))
        self.assertEqual(b.ram[0x801:0x801+len(prg)],prg)
        self.assertEqual(u16(b.ram[0x2d:0x2f]),0x801+len(prg))

    def test_text_and_cursor(self):
        b = fixture()
        b.feed(b'\x12HELLO\x92 '+b'ABCD'*15 + b'\xff\xb4\xfe')
        self.assertEqual(b.ram[0x400:0x406],bytes([136,133,140,140,143,32]))
        self.assertEqual(b.ram[0x406:0x442],bytes([1,2,3,4])*15)
        self.assertEqual(b.tx,bytes([26,1]))
        b.feed(b'\xff\xb5\x05\x17\xb0\x0b\x03\xff\xb4\xfe',[1]*11)
        self.assertEqual(b.tx[-2:],bytes([11,3]))
        b.feed(b'\xff\xb7\x0eXYZ\xff\xb4')
        self.assertEqual(b.io[0x800+331:0x800+334],bytes([14])*3)
        self.assertEqual(b.tx[-2:],bytes([14,3]))

    def test_screen_controls_and_graphics(self):
        b = fixture()
        b.feed(b'\xff\xb2\0\x91\0\x06\x98\x9a\x01'+word(0)+word(0)+b'\xfe')
        self.assertEqual(b.ram[0x2000],128)
        b.feed(b'\xff\x9b\x01'+word(0)+word(0)+word(7)+word(0)+b'\xfe')
        self.assertEqual(b.ram[0x2000],255)
        b.feed(b'\xff\xb3\x8a\x26\xfe')
        self.assertEqual((b.get('WTOP'),b.get('SPLITRST')),(10,128))
        b.feed(b'\xff\xb3\0\0\x90\0\0\x06\xfe')
        self.assertEqual(b.get('WTOP'),0)

    def test_keyboard_close_reconnect(self):
        b = fixture()
        for k in (0x14,0x8d,65):
            b.ram[0xc6] = 1
            b.ram[0x277] = k
            b.run('Keyboard')
            b.run('netRefill')
        self.assertEqual(b.tx,b'\x14\nA')
        b.ram[0xc6] = 1
        b.ram[0x277] = 0x8c
        b.run('menuWait')
        self.assertEqual(b.cmdlog[-1],b'\x03\x09\0')
        self.assertEqual(b.get('connected'),0)
        b.keys.append(13)
        b.run('TerminalLoop')
        self.assertEqual(b.cmdlog[-1],b.cmdlog[0])
        b.ram[0xc6] = 1
        b.ram[0x277] = 3
        b.run('BASWRM')
        self.assertEqual(b.cmdlog[-1],b'\x03\x09\0')

    def test_program_survives_menu(self):
        b=fixture()
        p=bytes(range(256))*21
        b.feed(block(0x801,p))
        b.ram[0xc6]=1
        b.ram[0x277]=0x8c
        b.run('menuWait')
        b.keys.append(3)
        b.run('BASWRM')
        self.assertEqual(b.ram[0x801:0x801+len(p)],p)
        self.assertEqual(u16(b.ram[0x2d:0x2f]),0x801+len(p))

    def test_abort_and_errors(self):
        for what in ('absent','dns','timeout','badsize','badstatus','eof','truncated','idle','reset'):
            with self.subTest(what=what):
                b = Bus().boot()
                b.ident = 0 if what=='absent' else 0xc9
                b.openError = b'84,UNRESOLVED HOST' if what=='dns' else None
                if what in ('absent','dns'):
                    b.keys.extend(b'\x85HOST\r')
                    b.run('netConnect')
                else:
                    b.connect()
                if what=='timeout':
                    b.tickstep=110
                    b.stall=True
                if what=='reset': b.inject=(word(65535), b'02,NO DATA: 104')
                if what=='badsize': b.inject=(word(893), b'00,OK')
                if what=='badstatus': b.inject=(b'', b'12,SEND ERROR')
                if what=='truncated': b.inject=(word(4)+b'XY', b'00,OK')
                if what=='idle':
                    b.tickstep=250
                    b.rx.extend(b'\xff\x80')
                if what=='eof':
                    b.closed=True
                    b.rx.extend(b'\xff\x82\xfe')
                    b.keys.append(13)
                b.run('NetFailure')
                self.assertEqual(chr(b.cpu.a),{'absent':'I','dns':'E','timeout':'T',
                    'reset':'E','badsize':'P','badstatus':'E','eof':'C','truncated':'P','idle':'T'}[what])
                b.run('menuWait')
                self.assertEqual(b.get('connected'),0)
                self.assertEqual(b.ram[1]&7,7)

    def test_edit_and_dial_without_disk(self):
        b=Bus().boot()
        b.keys.extend(b'\x862LOCALHOST:12345\rLOCAL TCP\r')
        b.run('edit')
        b.run('menuWait')
        self.assertEqual(b.file_calls, [])
        b.keys.append(50)
        b.run('TerminalLoop')
        self.assertEqual(b.cmdlog[0], b'\x03\x07'+word(12345)+b'localhost\0')

    def test_crc_and_disk_retry(self):
        b = fixture(True)
        b.rx.extend(b'\xff\x86\xf0ABC\0')
        b.run('ConfirmDownload')
        self.assertEqual(b.mem('_drives',8), bytes([8]+[255]*7))
        b.ram[0xc5] = 0x19
        data = bytes(range(256))
        bad = bytearray(diskblock(data))
        bad[3] ^= 1
        b.feed(bad+diskblock(data)+diskblock(b'ABC')+bytes(6)+b'\xff\xa3\x82\xfe',
               [1,0,1,2,0,8,2,80,10,5,0,2])
        self.assertEqual(b.disk,data+b'ABC')
        self.assertEqual(b.tx,b'\x81\xaa\x81\x81\x02')
        self.assertEqual(b.get('downloadOn'),0)

    def test_no_drive_cancel(self):
        b = fixture()
        b.feed(b'\xff\x86\0ABC\0'+bytes(6)+b'\xff\xa2\xfe')
        self.assertEqual(b.tx,b'B'+ID)

    @unittest.skipUnless(ROM, "Optional KERNAL ROM path")
    def test_raster_in_session(self):
        b=fixture()
        b.raster=True
        b.feed(b'\xff\xb3\x8a\x26\xfe')
        b.run(lambda m: m.raster_count >= 5 and m.cpu.pc == LABEL['IdleLoop'])
        self.assertEqual(b.get('connected'),1)
        b.feed(b'\xff\xb3\0\0\x90\0\0\x06\xfe'+bytes([147])+b'ABCD'*210+b'\xff\xa2\xfe')
        self.assertEqual(b.tx,ID)
        self.assertEqual(b.ram[1024:1024+840],bytes([1,2,3,4])*210)

    def test_ntsc(self):
        b=Bus()
        b.ram[0x2a6]=0
        b.boot().connect()
        b.feed(b'\xff\xa4\x00\xfe\xff\x83'+b'\x84'*550+b'\0\xfe')
        self.assertEqual(b.tx, bytes([1,128]))
        self.assertEqual([v for t,v in b.samples],[4,8]*550)
        self.assertAlmostEqual((b.samples[-1][0]-b.samples[0][0])/1099,93,places=1)

    def test_pcm(self):
        b=fixture()
        s=bytes(i%255+1 for i in range(4800))
        b.feed(b'\xff\x83'+s+b'\x00\x00\xfe\xff\xa2\xfe',[2,0,1,128,42,50,892,200,7])
        self.assertEqual([v for t,v in b.samples],[n for v in s for n in (v&15,v>>4)])
        self.assertEqual(b.tx,ID)
        self.assertLess(max(v[0]-u[0] for u,v in zip(b.samples,b.samples[1:])),105)
        b.keypress=True
        b.feed(b'\xff\x83\x81\x82\0\0\xfe\xff\xa3\x81\xfe')
        self.assertEqual(b.tx[-2:],bytes([255,1]))

    def test_x_stops_pcm_and_sid(self):
        b=fixture()
        b.xkey=True
        b.feed(b'\xff\x83\x81\x82\0\0\xfe\xff\xa3\x82\xfe')
        self.assertEqual(b.tx,bytes([255,2]))
        packet=b'\x05\0\0\0\1\x0a\xff'
        b.feed(b'\xff\x84'+packet*50+b'\0\xff\xa3\x82\xfe')
        self.assertEqual(b.tx,bytes([255,2,255,2]))

    def test_sid(self):
        b=fixture()
        order=bytes(reversed(range(25)))
        packet=b'\x05\0\0\0\1\x0a\xff'
        t0=b.cpu.processorCycles
        b.feed(b'\xff\x85'+order+b'\x84'+packet*155+b'\0\xff\xa3\x82\xfe',
               [1,1,0,2,10,25,5,0,2,256],limit=1_800_000)
        self.assertGreater(b.cpu.processorCycles-t0,154*312*63)
        self.assertEqual(b.sid.count((0xd418,10)),155)
        self.assertEqual(b.tx,b'\x01\x01\x02')

if __name__ == '__main__':
    unittest.main(verbosity=2)
