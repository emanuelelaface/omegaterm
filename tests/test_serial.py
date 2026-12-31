"""Run each assembled serial client against a flow-controlled virtual modem.
The User Port model puts individual 8N1 bits on PB0 at real line speed. It
decodes PA2 transitions independently of the routines in the program.
"""
import re
import unittest
from machine import Bus, ROOT
from test_uci import block, diskblock
from test_directory import DEFAULT, load, press

TARGETS = ('sl', '232', 'up')
BASES = (0xde00, 0xdf00, 0xd700)


class Link(Bus):
    def __init__(self, target, pal=True, base=0xde00, delay=12):
        name = 'omegaterm-' + target
        labels = {n:int(v, 16) for n,v in re.findall(
            r'^\s*(\w+)\s*=\s*\$([a-fA-F0-9]+)', (ROOT/'.obj'/(name+'.sym')).read_text(), re.M)}
        super().__init__((ROOT/'build'/(name+'.prg')).read_bytes(), labels)
        self.target, self.base, self.delay = target, base, delay
        self.ram[0x2a6] = int(pal)
        self.clock = 985248 if pal else 1022727
        self.period = self.clock / (38400 if target=='sl' else 57600)
        self.io[0xd00] = 0x07
        self.io[0xd02] = 0x3f
        self.io[0xd01] = 0x41
        self.rts = False
        self.active = self.full = None
        self.serial_errors = 0
        self.present = True
        self.cts = True
        self.regs = [0]*8
        self.writes = []
        self.line = []
        self.held = []
        self.volumes = []
        self.chip_timer = None
        self.fakeDrive = True

    def wire(self, now):
        # Start the next byte only when the previous stop bit has finished.
        while self.active is not None and now >= self.start + 10*self.period:
            if self.target != 'up':
                if self.full is not None:
                    self.serial_errors |= 4
                self.full = self.active
            self.active = None
            if self.rts and self.rx:
                self.start += 10*self.period
                self.active = self.rx.pop(0)
        if self.rts and self.active is None and self.rx:
            self.start = now+self.delay
            self.active = self.rx.pop(0)

    def flow(self, enabled):
        now = self.cpu.processorCycles
        self.wire(now)
        if self.rts != enabled:
            self.held.append((now,enabled))
            self.rts = enabled
            self.wire(now)

    def __getitem__(self, a):
        if 0xd000 <= a < 0xe000 and self.ram[1]&7 >= 5:
            now = self.cpu.processorCycles
            if 0xdf1c <= a <= 0xdf1f:
                raise AssertionError('Serial client touched UCI')
            if a == 0xdd0d and self.chip_timer is not None:
                if now >= self.chip_timer:
                    self.chip_timer += self.timer_a
                    return 1
                return 0
            if self.target == 'up':
                if a == 0xdd01:
                    self.wire(now)
                    bit = 1
                    if self.active is not None and now >= self.start:
                        pos = int((now-self.start)/self.period)
                        bit = ((0x200 | self.active<<1) >> pos) & 1
                    return (self.io[0xd01]&0xbe) | (64 if self.cts else 0) | bit
            elif any(base <= a <= base+7 for base in BASES):
                assert self.base <= a <= self.base+7,hex(a)
                self.wire(now)
                off = a-self.base
                if not self.present:
                    return 255
                if off == 1:
                    return (16 if self.cts else 0) | (8 if self.full is not None else 0) | self.serial_errors
                if off == 0:
                    val = self.full
                    self.full = None
                    self.serial_errors = 0
                    return val or 0
                return self.regs[off]
        return super().__getitem__(a)

    def __setitem__(self, a, v):
        if 0xd000 <= a < 0xe000 and self.ram[1]&7 >= 5:
            now = self.cpu.processorCycles
            if 0xdf1c <= a <= 0xdf1f:
                raise AssertionError('Serial client touched UCI')
            if a==0xd418:
                self.volumes.append((now, v))
            if a==0xdd0e:
                self.timer_a = 1+self.io[0xd04]+self.io[0xd05]*256
                self.chip_timer = now+self.timer_a if v&1 else None
            if self.target=='up':
                if a==0xdd01:
                    self.flow(v&6==6)
                if a==0xdd00:
                    self.line.append((now, (v>>2)&1))
            elif any(base <= a <= base+7 for base in BASES):
                assert self.base <= a <= self.base+7, hex(a)
                self.writes.append((now,a-self.base,v))
                self.regs[a-self.base] = v
                if a==self.base:
                    self.tx.append(v)
                if a==self.base+2:
                    self.flow(v==11)
                return
        super().__setitem__(a, v)

    def sent(self, baud=57600):
        if self.target != 'up':
            return bytes(self.tx)
        unit = self.clock / baud
        result = bytearray()
        i = 0
        while i<len(self.line):
            start, bit = self.line[i]
            if bit:
                i+=1
                continue
            frame=self.line[i:i+10]
            assert len(frame)==10 and frame[-1][1]==1, frame
            for j,(when, value) in enumerate(frame):
                assert abs(when-start-j*unit)<unit*.42, (j,when-start,unit,frame)
            result.append(sum(value<<(j-1) for j,(_,value) in enumerate(frame[1:9],1)))
            i+=10
        return bytes(result)

    def raw(self):
        self.keys.append(0x87)
        self.run('TerminalLoop')
        return self

    def feed(self,data,limit=1_500_000):
        self.rx.extend(data)
        def done(b):
            if b.cpu.pc != b.labels['IdleLoop']:
                return False
            b.wire(b.cpu.processorCycles)
            return (not b.rx and b.active is None and b.full is None and not b.rts and
                    (b.target=='up' or b.get('acHead')==b.get('acTail')))
        self.run(done,limit)
        assert not self.serial_errors and not self.controls

    def back(self):
        self.cbm = self.f1 = True
        self.run('menuWait')
        self.cbm = self.f1 = False
        assert not self.rts and not self.get('connected')


class TestSerial(unittest.TestCase):
    def test_dial_directory_and_redial(self):
        for target in TARGETS:
            with self.subTest(target=target):
                b=load(Link(target).boot())
                self.assertEqual(b.sent(),b'')
                self.assertFalse(b.writes)
                b.keys.append(ord('1'))
                b.run('TerminalLoop')
                self.assertEqual(b.sent(), b'ATD omegabbs.scumm.it:6400\r')
                b.back()
                b.keys.append(13)
                b.run('TerminalLoop')
                self.assertEqual(b.sent(), b'ATD omegabbs.scumm.it:6400\r'*2)
                b.back()
                b.connect(b'ATDT 192.168.1.3:23')
                self.assertTrue(b.sent().endswith(b'ATD 192.168.1.3:23\r'))
                b.back()
                b.connect(b'HELLO.EXAMPLE')
                self.assertTrue(b.sent().endswith(b'ATD hello.example:6400\r'))

    def test_feature_replies(self):
        for target in TARGETS:
            with self.subTest(target=target):
                b=Link(target).boot().raw()
                self.assertFalse(b.sent())
                b.feed(bytes.fromhex('ff a2 a4 02 a4 06 a3 87 a3 83 a3 93 fe'))
                ident=('RTOMEGATERM 1.0 '+target.upper()).ljust(22).encode()
                if target=='sl':
                    ident=b'RTRETROTERM-SL OMEGA64'
                speed=10 if target=='sl' else 11
                self.assertEqual(b.sent(),ident+bytes([0,8,1,speed,2,0,9,128,0,4]))
                b.back()
                if target=='up':
                    self.assertEqual(b.io[0xd02:0xd04],bytes([0x3f,0]))
                    self.assertEqual(b.io[0xd00]&7,7)
                else:
                    self.assertEqual(b.regs[2],2)

    def test_acia_page_and_speed(self):
        for target in ('sl','232'):
            for i,page in enumerate(BASES):
                with self.subTest(target=target,page=page):
                    b=Link(target,base=page).boot()
                    for k in range(i):
                        press(b,b'B')
                    b.raw()
                    self.assertEqual(b.regs[3], 31 if target=='sl' else 16)
                    self.assertEqual(b.regs[7], 0 if target=='sl' else 2)
                    b.feed(b'\xff\xa3\x82\xfe')
                    self.assertEqual(b.sent(),b'\x02')
                    b.back()

    def test_binary_blocks_escaped_controls_and_wide(self):
        for target in TARGETS:
            with self.subTest(target=target):
                b=Link(target).boot()
                press(b,b'C')
                b.raw()
                data=bytes(range(256))*2+b'\xfe\xff\0'
                b.feed(b'\xff\xa4\x01\xfe'+block(0x20fd,data)+b'\xff\xa3\x82\xfe')
                self.assertEqual(b.ram[0x20fd:0x20fd+len(data)],data)
                self.assertEqual(b.sent(),bytes([2,80,25,2]))

    def test_pcm_stream_and_suffix(self):
        samples=bytes(range(1,256))*2
        expected=[v for packed in samples for v in (packed&15, packed>>4)]
        for target in TARGETS:
            for pal in (True,False):
                with self.subTest(target=target,pal=pal):
                    b=Link(target,pal).boot().raw()
                    b.volumes.clear()
                    b.feed(b'\xff\x83'+samples+bytes.fromhex('00 fe ff a3 82 fe'))
                    sound=[v for t,v in b.volumes]
                    if target=='up':
                        self.assertEqual(sound[:2],[0,0])
                        sound=sound[2:]
                    self.assertEqual(sound[:len(expected)],expected)
                    self.assertEqual(b.sent(),b'\x02')

    def test_outgoing_keyboard_and_direct_mode(self):
        for target in TARGETS:
            with self.subTest(target=target):
                b=Link(target).boot().raw()
                b.feed(b'\x93HELLO\xff\xa4\x01\xfe')
                for k in b'AT\r\x14\x8d':
                    b.ram[0xc6]=1
                    b.keys.append(k)
                    b.cpu.step()
                    b.run(lambda t: not t.keys and t.cpu.pc==t.labels['IdleLoop'])
                self.assertEqual(b.sent(),bytes([2,40,25])+b'AT\r\x14\n')
                self.assertFalse(b.rts)
                self.assertFalse(b.controls)

    def test_slow_bootstrap_is_opt_in(self):
        for target in TARGETS:
            for n,rate in enumerate((1200,2400,300)):
                with self.subTest(target=target, baud=rate):
                    b=Link(target,pal=n!=2).boot()
                    for i in range(n):
                        press(b,b'R')
                    self.assertFalse(b.writes or b.line)
                    b.keys.append(ord('I'))
                    b.run('TerminalLoop')
                    self.assertEqual(b.sent(rate),b'ATF0B'+(b'38400' if target=='sl' else b'57600')+b'\r')
                    if target!='up':
                        self.assertEqual([v for _,off,v in b.writes if off==3][1],(0x17,0x18,0x15)[n])
                        self.assertEqual(b.regs[3], 31 if target=='sl' else 16)

    def test_no_serial_poll_across_split(self):
        for target in TARGETS:
            with self.subTest(target=target):
                b=Link(target).boot().raw()
                b.feed(bytes([255,0xb3,0x8a,0x62,254]))
                b.put('activeSplit',128)
                b.held.clear()
                b.cpu.processorCycles = 118*63
                b.call('serialRead')
                self.assertGreaterEqual(b.held[0][0],129*63)
                self.assertFalse(b.rts)
                self.assertFalse(b.controls)

    def test_cancel_and_escape_during_incomplete_command(self):
        for target in TARGETS:
            with self.subTest(target=target):
                b=Link(target).boot().raw()
                for key in ('keypress','xkey'):
                    setattr(b,key,True)
                    b.feed(b'\xff\x83'+b'\x8f'*16+bytes.fromhex('00 fe ff a3 82 fe'))
                    setattr(b,key,False)
                self.assertEqual(b.sent(), b'\xff\x02'*2)
                b.rx.extend(b'\xff\x82\x40')
                b.run(lambda x:x.cpu.pc==x.labels['serCheck'] and not x.rx)
                b.back()
                self.assertFalse(b.rts)
                self.assertFalse(b.get('connected'))
                self.assertEqual(b.ram[1]&7,7)

    def test_sid_and_disk_transfer(self):
        for target in TARGETS:
            with self.subTest(target=target):
                b=Link(target).boot().raw()
                order=bytes(reversed(range(25)))
                packet=b'\x05\0\0\0\1\x0a\xff'
                b.feed(b'\xff\x85'+order+b'\x84'+packet*3+b'\0\xff\xa3\x82\xfe')
                self.assertEqual(b.sid.count((0xd418,10)),3)
                b.rx.extend(b'\xff\x86\xf0ABC\0')
                b.run('ConfirmDownload')
                b.ram[0xc5] = 0x19
                data=bytes(range(256))
                bad=bytearray(diskblock(data))
                bad[3]^=1
                b.feed(bad+diskblock(data)+bytes(6)+b'\xff\xa3\x82\xfe')
                self.assertEqual(b.disk,data)
                self.assertEqual(b.sent(),b'\x02\x81\xaa\x81\x02')

    def test_user_port_phase_variation_and_rts(self):
        for pal in (True,False):
            b=Link('up',pal).boot()
            press(b,b'<')
            press(b,b'>')
            self.assertEqual(b.get('pulseWidth'),13)
            b.raw()
            for phase in range(0,84):
                b.delay=phase
                b.rx.extend(bytes([(phase*89+13)&255]))
                b.call('GetParam')
                self.assertEqual(b.cpu.a,(phase*89+13)&255,(pal,phase))
                self.assertFalse(b.rts)
            self.assertTrue(all(b.held[i+1][0]-t<120 for i,(t,en) in enumerate(b.held) if en))

    def test_line_timeout_and_reopen(self):
        for target in TARGETS:
            with self.subTest(target=target):
                b=Link(target).boot().raw()
                b.tickstep=40
                b.rx.extend(b'\xff\x82\x62')
                b.run('menuWait')
                self.assertFalse(b.rts or b.get('connected'))
                self.assertEqual(b.get('reason'),ord('T'))
                b.raw()
                b.feed(bytes.fromhex('ff a3 82 fe'))
                self.assertEqual(b.sent(),b'\x02')

    def test_cts_stall_does_not_lock_terminal(self):
        for target in TARGETS:
            with self.subTest(target=target):
                b=Link(target).boot().raw()
                b.ram[0xc6]=1
                b.keys.append(65)
                b.tickstep=40
                b.cts=False
                b.run('menuWait')
                self.assertEqual(b.get('reason'),ord('T'))
                self.assertFalse(b.rts or b.get('connected'))

    def test_absent_acia_and_bad_frames(self):
        for target in ('sl','232'):
            with self.subTest(target=target):
                b=Link(target).boot()
                b.present=False
                press(b,bytes([0x87]))
                self.assertEqual(b.get('reason'),ord('I'))
                self.assertFalse(b.sent() or b.rts)
                b.present=True
                b.raw()
                b.full=255
                b.serial_errors=2
                b.run('menuWait')
                self.assertEqual(b.get('reason'),ord('E'))
                self.assertFalse(b.get('connected') or b.rts)
                self.assertFalse(b.sent())

    def test_acia_full_duplex_queue_wrap(self):
        for target in ('sl','232'):
            with self.subTest(target=target):
                b=Link(target).boot().raw()
                # Interleave requests and replies, keeping the average
                # bitrate below the modem limit while wrapping the FIFO.
                for i in range(10):
                    b.feed(b'\xff\xa2\xfe'+b'Z'*28+b'\xff\xa3\x82\xfe')
                self.assertEqual(len(b.sent()),250)
                for i in range(10):
                    self.assertEqual(b.sent()[25*i:25*i+2],b'RT')
                    self.assertEqual(b.sent()[25*i+22:25*i+25],bytes([0,8,2]))

    def test_serial_binaries_in_disk_image(self):
        from d64 import DiskImage
        with DiskImage(ROOT/'build/omegaterm.d64') as disk:
            for target in TARGETS:
                stem='omegaterm-'+target
                prg=(ROOT/'build'/(stem+'.prg')).read_bytes()
                self.assertNotIn(DEFAULT,prg)
                self.assertNotIn(b'OMEGABBS.SCUMM.IT',prg)
                self.assertNotIn(b'ULTIMATE',prg)
                self.assertNotIn(b'RTOMEGATERM 1.0 UCI',prg)
                with disk.path(stem.upper().encode()).open() as f:
                    self.assertEqual(f.read(), prg)
