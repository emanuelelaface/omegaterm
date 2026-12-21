"""Fault injection for the assembled terminal. No cartridge firmware required."""
import unittest
from collections import deque
from machine import Bus, ROM, word
from test_uci import ID, block, diskblock

CLOSE = b'\x03\x09\x00'
WHO = b'\xff\xa2\xfe'
OK = b'00,OK'
IDLE = b'02,NO DATA: 11'


class GapBus(Bus):
    """Hide a non-destructive flag temporarily without removing any FIFO bytes."""
    gap = None

    def __getitem__(self, address):
        v = super().__getitem__(address)
        if address == 0xdf1c and self.gap and (v & 0x30) == 0x20:
            which, left, n = self.gap
            match = len(self.status if which == 0x40 else self.reply) == left
            if match:
                self.gap = (which, left, n-1) if n > 1 else None
                v ^= which
        return v


class MultiBus(Bus):
    """Split one socket READ reply across several UCI acknowledgements."""
    split_at = None
    def __init__(self):
        super().__init__()
        self.pending = deque()

    def __setitem__(self, a, v):
        if a == 0xdf1c and v == 2 and self.pending:
            self.assert_part_empty()
            super().__setitem__(a, v)
            self.reply = deque(self.pending.popleft())
            self.busy = 4
            if self.pending:
                self.state = 0x30
            else:
                self.status = deque(OK)
                self.state = 0x20
            return
        super().__setitem__(a,v)
        if a == 0xdf1c and v == 1 and self.split_at and self.cmdlog[-1][1] == 16:
            data = bytes(self.reply)
            self.pending = deque(data[i:j] for i,j in zip(self.split_at, self.split_at[1:]+[len(data)]))
            self.reply = deque(data[:self.split_at[0]])
            self.split_at = None
            self.status.clear()
            self.state = 0x30

    def assert_part_empty(self):
        assert self.state == 0x30 and not self.reply


class Recovery(unittest.TestCase):
    def test_multipart_no_reread(self):
        for cuts in [[2,9,258,466],[7,14,521],[10,522]]:
            b = MultiBus().boot().connect()
            b.split_at = cuts
            data = bytes(range(256))*2
            pkt = block(0x3021,data) + WHO
            self.assertEqual(len(pkt)+2,525)
            b.feed(pkt)
            self.assertEqual(b.ram[0x3021:0x3221],data)
            self.assertEqual(b.tx,ID)
            self.assertEqual(sum(cmd[1]==16 for cmd in b.cmdlog),1)
            self.assertFalse(b.pending)

    def test_multipart_status_only_tail(self):
        b = MultiBus().boot().connect()
        b.split_at = [2,3,5]
        b.feed(WHO)
        self.assertEqual(b.tx,ID)
        self.assertFalse(b.pending)

    def test_idle_compatibility_and_text(self):
        b = Bus().boot().connect()
        for header in [b'', word(0), word(65535)]:
            b.inject = (header, IDLE)
            b.feed(b'ABC')
            self.assertIsNone(b.inject)
            self.assertTrue(b.get('connected'))
        b.feed(WHO)
        self.assertEqual(b.ram[1024:1033], bytes([1, 2, 3])*3)
        self.assertEqual(b.tx, ID)
        self.assertNotIn(CLOSE, b.cmdlog)

    def test_flag_gaps_during_read(self):
        for flag, left, text in [(0x40,5,b'HELLO'), (0x40,4,b'HELLO'),
                                 (0x80,7,b'HELLO'), (0x80,6,b'HELLO'),
                                 (0x80,5,b'HELLO'), (0x80,1,b'HELLO'),
                                 (0x80,0,b'HELLO'), (0x80,232,b'A'*280)]:
            with self.subTest(flag=flag, left=left):
                b = GapBus().boot().connect()
                b.gap = (flag, left, 5)
                b.feed(text)
                self.assertIsNone(b.gap)
                self.assertEqual(b.ram[1024:1024+len(text)], bytes(c & 63 for c in text))
                self.assertEqual(sum(cmd[1] == 16 for cmd in b.cmdlog), 1)
                b.feed(WHO)
                self.assertEqual(b.tx, ID)

    def test_irregular_text_fragmentation(self):
        b = Bus().boot().connect()
        b.feed((b'OMEGATERM ' * 65) + WHO, [n for i in range(35) for n in (0,0,0,0,1,2,7,10)],
               limit=2_500_000)
        self.assertEqual(b.tx, ID)
        self.assertEqual(b.ram[1024:1674], bytes(c & 63 for c in b'OMEGATERM ' * 65))
        self.assertEqual(b.get('connected'), 1)
        self.assertNotIn(CLOSE, b.cmdlog)

    def test_write_zero_then_partial(self):
        class FirstZero(Bus):
            zero = True
            def command(self,c):
                if c[1] == 17 and self.zero:
                    self.zero = False
                    return word(0), OK
                return super().command(c)
        b = FirstZero().boot().connect()
        b.sendmax = 4
        b.feed(WHO)
        self.assertEqual(b.tx, ID)
        self.assertEqual(sum(cmd[1] == 17 for cmd in b.cmdlog), 7)

    def test_zero_write_is_bounded(self):
        b = Bus().boot().connect()
        b.sendmax = 0
        b.tickstep = 140
        b.rx.extend(WHO)
        b.run('NetFailure')
        self.assertEqual(b.cpu.a, ord('T'))
        b.run('menuWait')
        self.assertIn(CLOSE, b.cmdlog)
        self.assertFalse(b.tx)

    def test_bad_address_is_skipped(self):
        for addr, length in [(0xbfff,2),(0xd020,900),(0xdf1c,4097),(0xfff0,32),(0x0001,256)]:
            with self.subTest(addr=addr, length=length):
                b = Bus().boot().connect()
                payload = (b'\xff\xa2\xfe\x00\xff\x82'*700)[:length]
                before = bytes(b.ram[0xbffe:0xc003])
                b.feed(block(addr,payload) + WHO, [8,0,1,7,0,120,892])
                self.assertEqual(bytes(b.ram[0xbffe:0xc003]), before)
                self.assertEqual(b.tx, ID)
                self.assertEqual(b.get('connected'), 1)
                self.assertEqual(b.get('recovery'), ord('M'))
                self.assertEqual(b.io[0x20],2)

    def test_bad_sid_frame_and_register_table(self):
        b = Bus().boot().connect()
        b.feed(b'\xff\x85'+bytes([25])+bytes(range(24))+b'\xfe'+WHO)
        self.assertEqual(b.mem('regtable',25),bytes(range(25)))
        self.assertEqual(b.get('recovery'),ord('S'))
        self.assertEqual(b.tx,ID)
        b.feed(b'\xff\x84\x02\xff\xfe\xff\x20'+b'\xff'*32+b'\xff\x04\0\0\0\0\xff\0'+WHO)
        self.assertEqual(b.get('connected'),1)
        self.assertEqual(b.tx,ID+ID)

    def test_disk_oversize_keeps_connection(self):
        b = Bus()
        b.fakeDrive = True
        b.boot().connect()
        b.rx.extend(b'\xff\x86\xf0TEST\0')
        b.run('ConfirmDownload')
        b.ram[0xc5] = 0x19
        b.feed(diskblock(b'X'*257)+bytes(6)+WHO, [4,0,3,200])
        self.assertEqual(b.disk,b'')
        self.assertEqual(b.tx,b'\x81\x42'+ID)
        self.assertEqual(b.get('connected'),1)
        self.assertEqual(b.get('downloadOn'),0)
        self.assertEqual(b.get('recovery'),ord('D'))

    def test_precise_errors_and_reconnect(self):
        cases = [
            (word(1)+b'A', b'0', 'R2 - MISSING STATUS'),
            (b'\x01', OK, 'R3 - MISSING HEADER'),
            (word(893), OK, 'R4 - BAD BYTE COUNT'),
            (word(2)+b'X', IDLE, 'R4 - BAD BYTE COUNT'),
            (word(4)+b'XY', OK, 'R5 - TRUNCATED DATA'),
            (word(2)+b'ABC', OK, 'R6 - EXTRA DATA'),
        ]
        for data, status, message in cases:
            with self.subTest(message=message):
                b = Bus().boot().connect()
                b.inject = (data,status)
                b.run('menuWait')
                self.assertEqual(b.get('fault'),ord(message[1]))
                if ROM:
                    self.assertIn('UCI '+message,b.screen_lines()[19])
                    self.assertIn('RETURN  RECONNECT',b.screen_lines()[20])
                self.assertEqual(b.cmdlog[-1],CLOSE)
                b.keys.append(13)
                b.run('TerminalLoop')
                b.feed(WHO)
                self.assertEqual(b.tx,ID)


class LocalEscape(unittest.TestCase):
    def leave(self, b, closed=True, limit=280_000):
        prev = bytes(b.tx)
        b.cbm = b.f1 = True
        b.run('menuWait',limit=limit)
        self.assertEqual(b.get('connected'), 0)
        self.assertEqual(b.mem('rxLeft',2), bytes(2))
        self.assertEqual(b.cpu.sp, b.get('savedSP'))
        self.assertEqual(b.ram[1]&7,7)
        self.assertEqual(b.ram[0xc6], 0)
        self.assertEqual(b.io[0x1a], 0)
        self.assertEqual(b.io[0x418], 0)
        self.assertEqual(b.io[0xc00], 255)
        self.assertEqual(b.tx, prev)
        if ROM:
            self.assertIn('OMEGATERM', b.screen_lines()[0])
            self.assertIn('C=+F1', b.screen_lines()[17])
        if closed:
            self.assertEqual(b.cmdlog[-1], CLOSE)
        b.cbm = b.f1 = b.stall = False

    def test_idle_and_redial(self):
        b = Bus().boot().connect(b'ATD192.0.2.20:6400')
        b.run('IdleLoop')
        self.leave(b)
        b.keys.append(13)
        b.run('TerminalLoop')
        self.assertEqual(b.cmdlog[-1], b.cmdlog[0])
        b.feed(WHO)
        self.assertEqual(b.tx, ID)

    def test_regular_function_keys(self):
        b = Bus().boot().connect()
        for cbm,f1,modifier,key in [(False,True,0,0x85),(False,True,1,0x89),
                                     (True,False,2,0xa7),(False,False,0,65)]:
            b.cbm,b.f1 = cbm,f1
            b.ram[0x28d] = modifier
            b.ram[0xc6] = 1
            b.ram[0x277] = key
            b.run('Keyboard')
            b.run('netRefill')
        self.assertEqual(b.tx,b'\x85\x89A')
        self.assertEqual(b.get('connected'), 1)

    @unittest.skipUnless(ROM, 'Requires the KERNAL keyboard scan')
    def test_live_matrix_with_raster_irq(self):
        b = Bus().boot().connect()
        b.raster = True
        b.feed(b'OMEGATERM\r')
        b.run(lambda s:s.raster_count > 3)
        b.cbm = True
        b.run(lambda s:s.ram[0x28d] == 2)
        self.leave(b)
        self.assertFalse(b.tx)

    def test_eof_screen_shortcut(self):
        b = Bus().boot().connect()
        b.closed = True
        b.run('NetFailure')
        self.leave(b,False)
        self.assertNotIn(CLOSE,b.cmdlog)

    def test_kernal_chord(self):
        b = Bus().boot().connect()
        b.ram[0x28d] = 2
        b.ram[0xc6] = 1
        b.ram[0x277] = 0x89
        b.run('menuWait')
        self.assertEqual(b.cmdlog[-1], CLOSE)
        self.assertFalse(b.tx)

    def test_waiting_for_parameter_or_block(self):
        for prefix in [b'\xff\xb0\x06', b'\xff\x81\x10\x82'+word(8000)+b'HELLO',
                       b'\xff\x83', b'\xff\x84\x05\x00', b'\xff\x85\x10']:
            with self.subTest(prefix=prefix):
                b = Bus().boot().connect()
                b.rx.extend(prefix)
                b.run(lambda s:len(s.cmdlog) > 4)
                self.leave(b)

    def test_busy_read_and_stuck_close(self):
        b = Bus().boot().connect()
        b.stall = True
        b.run(lambda s:s.state and s.cmdlog[-1][1] == 16)
        self.leave(b)
        self.assertIn(12,b.controls)
        self.assertFalse(b.state)
        b.keys.append(13)
        b.run('TerminalLoop')
        b.feed(WHO)
        self.assertEqual(b.tx, ID)

    def test_cartridge_ignores_abort(self):
        class Wedged(Bus):
            stuck = False
            def __getitem__(self, a):
                if a == 0xdf1c and self.stuck:
                    return 0x11
                return super().__getitem__(a)
        b = Wedged().boot().connect()
        b.run('netPush')
        b.stuck = True
        b.run(lambda s:s.state and s.cmdlog[-1][1] == 16)
        self.leave(b,False)
        self.assertEqual(b.controls[-1],12)

    def test_write_wait(self):
        b = Bus().boot().connect()
        b.rx.extend(WHO)
        b.run(lambda s:s.cmdlog[-1][1] == 17)
        b.stall = True
        self.leave(b)
        self.assertEqual(b.tx,ID)

    def test_busy_connect(self):
        b = Bus().boot()
        b.stall = True
        b.keys.extend(b'\x85HOST\r')
        b.run(lambda s:s.state and s.cmdlog[-1][1] == 7)
        self.leave(b,False)
        self.assertEqual(b.controls[-1],12)
        self.assertFalse(b.state)

    def test_during_audio(self):
        for data, stop in [(b'\xff\x83'+b'\x56'*900,lambda m:len(m.samples) > 30), (b'\xff\x84'+b'\x04\0\0\0\0'*10,'sidFrame')]:
            b = Bus().boot().connect()
            b.rx.extend(data)
            b.run(stop)
            self.leave(b)

    def test_disk_prompt_and_open_file(self):
        for writing in [False, True]:
            b = Bus()
            b.fakeDrive = True
            b.boot().connect()
            b.rx.extend(b'\xff\x86\xf0TEST\0')
            b.run('ConfirmDownload')
            if writing:
                b.ram[0xc5] = 0x19
                b.rx.extend(diskblock(b'ABC'))
                b.run(lambda s:len(s.disk)==3 and len(s.tx)==2)
            self.leave(b)
            self.assertEqual(b.get('downloadOn'), 0)
            self.assertEqual(b.output,0)


if __name__ == '__main__':
    unittest.main(verbosity=2)
