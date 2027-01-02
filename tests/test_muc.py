"""PRG and emulated UCI integration. Raster timing requires a separate VIC-II."""
import unittest
from machine import Bus, LABEL, word
from test_uci import block
from test_directory import DEFAULT, START, END, load, press
from test_wide import UPPER, upper

CAPS = bytes.fromhex("ff a3 93 a3 a4 a4 05 fe")
YES = bytes((4, 1, 1, 128))
NO = bytes((128, 1, 1, 0))
SIZE = 31294


def packet(data, mode=0, fmt=1):
    return bytes((255, 0x93, fmt, mode)) + word(len(data)) + data + bytes((254,))


class Keyboard(Bus):
    held = ()

    def __getitem__(self, a):
        v = super().__getitem__(a)
        if a == 0xdc01 and (self.ram[1] & 7) >= 5:
            for row, col in self.held:
                if not self.io[0xc00] & (1 << row):
                    v &= ~(1 << col)
        return v


class Beam(Keyboard):
    """Lets the wait loops of the frame setup finish. No display timing."""
    def __getitem__(self, a):
        v = super().__getitem__(a)
        if a == 0xd011 and (self.ram[1] & 7) >= 5:
            v = v & 127 | (self.cpu.processorCycles//63 % 312 >> 8) << 7
        return v


class TestMuc(unittest.TestCase):
    def test_pal_and_ntsc(self):
        for pal in (1, 0):
            b = Bus()
            b.ram[0x2a6] = pal
            b.boot().connect().feed(CAPS, [1, 2, 0, 3])
            self.assertEqual(b.tx, YES if pal else NO)
        self.assertLessEqual(LABEL['muEnd'], 0x1fc0)
        self.assertLessEqual(LABEL['rxBase'] + LABEL['packetSize'], LABEL['muHeader'])

    def test_reject_drain_and_keep_sync(self):
        b = Bus().boot().connect()
        b.feed(packet(b'') + packet(b'\xff\xa2\xfe') + CAPS)
        self.assertEqual(b.tx, YES)
        data = bytes(13) + b'\x10' + bytes([255]) * (SIZE - 14)
        b.feed(packet(data) + CAPS, limit=3200000)
        self.assertEqual(b.tx, YES * 2)
        self.assertEqual(b.get('directoryReleased'), 0)

    def test_download_takes_precedence(self):
        b = Bus().boot().connect()
        b.feed(block(0x0ffe, b'OK') + block(0x2000, b'OK') + CAPS)
        self.assertEqual(b.tx, YES)
        b.feed(block(0x0fff, b'ABC') + CAPS)
        self.assertEqual(b.tx, YES + NO)
        self.assertEqual(b.ram[0x0fff:0x1002], b'ABC')
        b.feed(packet(bytes(SIZE)) + CAPS, limit=3200000)
        self.assertEqual(b.tx, YES + NO * 2)
        self.assertEqual(b.ram[0x0fff:0x1002], b'ABC')

    def test_matrix(self):
        b = Keyboard().boot().connect()
        b.ram[1] = 0x35
        for key, row, col, shift in [
            (49,7,0,0), (50,7,3,0), (51,1,0,0), (52,1,3,0),
            (13,0,1,0), (32,7,4,0), (20,0,0,0), (95,7,1,0),
            (81,7,6,0), (86,3,7,0), (77,4,4,0), (73,4,1,0),
            (43,5,0,0), (45,5,3,0), (29,0,2,0), (157,0,2,1),
            (17,0,7,0), (145,0,7,1), (140,0,3,1), (0,0,3,0)
        ]:
            b.put('muKey', 0)
            b.held = [(row, col)] + [(1, 7)] * shift
            b.call('muScan')
            self.assertEqual(b.get('muKey'), key)
        b.held = [(7, 5), (0, 4)]
        b.call('muScan')
        self.assertEqual(b.get('muKey'), 0x89)

    def check_data(self, b, d, cover=False):
        # Check both fields including the exceptional sprite wraps and
        # row crossing. Do not rely on any server or copyrighted pictures.
        addr = set()
        for y in range(184):
            r = y + 8
            i = 14 + (2*(91-y) if y<92 else 2*(y-92)+1)*170
            row = (r // 8) * 40
            band = r >= 118
            banks = bytes.fromhex('c0ccc4dcd8c8d4d0d0ccc4dcd8c8d4c0 a48c8480a8ac88a0a08c8480a8ac88a4')
            a = (banks[(r%16)+16*band]<<8) + row + 4
            m = (0xa000 if band else 0xe000) + row*8 + r%8 + 32
            s = (b.ram[LABEL['muSprHi']+y%16+16*band]<<8) + b.ram[LABEL['muSprLo']+y]
            for p in (0, 1):
                group = [a+j for j in range(35)] + [m+8*j for j in range(35)]
                for j in range(15):
                    offset = (0,1024,2048,3072,-5120)[j//3] if band else (j//3)*64
                    group.append(s+offset+j%3-(64 if y in (24,25) and j%3==2 else 0))
                group = [v ^ (p*0x8000) for v in group]
                addr.update(group)
                start = i+35*p
                sp = i+140+15*p
                self.assertEqual(bytes(b.ram[k] for k in group),
                    d[start:start+35]+d[start+70:start+105]
                    +(b'\xff'*3 if cover else d[sp:sp+3])+d[sp+3:sp+15], (p,y))
        self.assertEqual(len(addr), SIZE-14)

    def test_surround(self):
        # An empty first sprite hides screen columns 0-2 and the surround is
        # black. A single dot in it, here in the last row to arrive, keeps
        # the sprite in the picture and the light frame around it.
        banks = bytes.fromhex('c0ccc4dcd8c8d4d0d0ccc4dcd8c8d4c0 a48c8480a8ac88a0a08c8480a8ac88a4')
        for dot in (False, True):
            d = bytearray(range(14)) + bytes((j*37 + j//256) % 256 for j in range(SIZE-14))
            for i in range(184):
                for p in (0, 1):
                    d[154+170*i+15*p:157+170*i+15*p] = bytes(3)
            d[154+170*183+17] = dot
            b = Beam().boot().connect()
            b.rx.extend(packet(bytes(d), 3))
            b.run('muReady', limit=4500000)
            b.run('muSwapped')
            self.check_data(b, bytes(d), cover=not dot)
            for r in range(200):
                band = r >= 118
                row = (banks[r%16+16*band] << 8) + r//8*40
                strip = (3, 39) if 8 <= r < 192 else range(3, 40)
                sprite = (b.ram[LABEL['muSprHi']+(r-8)%16+16*band] << 8) + b.ram[LABEL['muSprLo']+r-8]
                for p in (0, 0x8000):
                    self.assertEqual({b.ram[row+k ^ p] for k in strip}, {255*dot}, (r, p))
                    if not dot and 3 <= r < 199:
                        third = sprite+2 - 64*(r in (32,33))
                        self.assertEqual([b.ram[k ^ p] for k in (sprite,sprite+1,third)], [255]*3, (r, p))
            b.cpu.pc = LABEL['muNext']
            b.run(lambda b: b.ram[b.cpu.pc:b.cpu.pc+3] == b'\x4c'+word(b.cpu.pc))
            # X, priority, multicolour, width and ink of the first sprite.
            self.assertEqual([b.io[k] for k in (0x06,0x1b,0x1c,0x1d,0x2a)],
                             [0x42,255,255,255,9] if dot else [0,0xf7,0xf7,255,0])
            self.assertEqual(b.io[0x15], 0xf8)

    def test_aborted_image_allows_disk_reload(self):
        b = load(Keyboard().boot()).connect()
        b.rx.extend(packet(bytes(SIZE)))
        b.run('muReadLine', limit=1500000)
        self.assertEqual(b.get('directoryReleased'), 2)
        b.cbm = b.f1 = True
        b.run('menuWait')
        b.cbm = b.f1 = False
        self.assertEqual(b.get('directoryReleased'), 0)
        self.assertEqual(b.ram[START:END], bytes(len(DEFAULT)))
        load(b)

    def test_receive_restore_redial(self):
        for wide in (False, True):
            b = load(Keyboard().boot())
            press(b,b'D')
            b.iec_files[9, b'OMEGA.BOOK'] = DEFAULT
            if wide:
                b.keys.append(ord("C"))
            b.connect()
            sp = b.cpu.sp
            for turn in (0, 1):
                d = bytes(range(14)) + bytes((j*37 + turn + j//256) % 256 for j in range(SIZE-14))
                code = bytes(b.ram[LABEL['recordPtr']:LABEL['directoryEnd']])
                b.rx.extend(packet(d, 3*turn))
                b.limits.extend([1,0,3,12,101,892,54,102,18])
                b.run('muReady', limit=4500000)
                snap = bytes(b.ram)
                self.assertEqual(b.get('muHow'), 3*turn)
                b.run('muSwapped')
                self.check_data(b,d)
                # Bus does not emulate sprite DMA or nested raster IRQs.
                # Exercise a pressed key and its release with the real stack.
                b.put('muSP', b.cpu.sp)
                b.held = [(7,4)]
                b.call('muScan')
                b.call('muScan')
                b.held = []
                b.cpu.pc = LABEL['muScan']
                b.feed(b'')
                self.assertEqual(b.cpu.sp, sp)
                self.assertEqual(b.get('columns'), 128 if wide else 0)
                self.assertEqual(b.get('connected'), 1)
                self.assertEqual(b.get('directoryReleased'), 0)
                self.assertEqual(b.ram[START:END],bytes(len(DEFAULT)))
                self.assertEqual(b.ram[LABEL['recordPtr']:LABEL['directoryEnd']],code)
                self.assertEqual(b.ram[0xd000:0xdc00], snap[0xd000:0xdc00])
                self.assertEqual(b.ram[0x8000:0x8400], snap[0x8000:0x8400])
                self.assertEqual(b.ram[0x9000:LABEL['hfSetupEnd']], snap[0x9000:LABEL['hfSetupEnd']])
                if wide:
                    self.assertEqual(upper(b), UPPER)
                self.assertEqual(b.ram[0xfffa:], snap[0xfffa:])
                b.feed(CAPS)
                self.assertEqual(b.tx, (b' '+YES)*(turn+1))
            b.ram[0xc6] = 1
            b.ram[0x277] = 0x8c
            b.run('menuWait')
            self.assertEqual(b.get('bookDrive'),9)
            press(b,b'\x88')
            self.assertEqual(b.ram[START:END],DEFAULT)
            self.assertEqual(b.iec_requests[-1],(9,b'OMEGA.BOOK,S,R',2))
            b.keys.append(13)
            b.run('TerminalLoop')
            b.feed(CAPS)
            self.assertEqual(b.tx[-len(YES):], YES)
