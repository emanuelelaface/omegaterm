"""Small test fixture for the actual assembled C64 binary.
Memory banking, CIA timing for audio and a strict model of UCI Target 3.
No ROMs distributed. Set C64_ROM_DIR to also exercise the original ROM paths.
"""
from pathlib import Path
from collections import deque
import os
import re
from py65.devices.mpu6502 import MPU

ROOT = Path(__file__).resolve().parents[1]
LABEL = {n: int(v, 16) for n, v in re.findall(
    r'^\s*(\w+)\s*=\s*\$([a-fA-F0-9]+)', (ROOT/'.obj/omegaterm.sym').read_text(), re.M)}
ROM = os.environ.get('C64_ROM_DIR')
PRG = (ROOT/'build/omegaterm.prg').read_bytes()

def word(n):
    return n.to_bytes(2, 'little')

def u16(b):
    return int.from_bytes(b, 'little')

class Bus:
    def __init__(self, prg=PRG, labels=LABEL):
        self.labels = labels
        self.ram = bytearray(65536)
        self.io = bytearray(4096)
        self.cpu = MPU(memory=self, pc=0x080e)
        self.ram[1] = 0x37
        if ROM:
            self.kernal_rom = (Path(ROM)/'kernal-901227-03.bin').read_bytes()
            self.basic = (Path(ROM)/'basic-901226-01.bin').read_bytes()
            assert len(self.kernal_rom) == len(self.basic) == 8192
            self.ram[0x314:0x334] = self.kernal_rom[0x1d30:0x1d50]
        self.ram[0x289] = 10
        self.ram[0x28f:0x291] = word(0xeb48)
        self.ram[0x288] = 4
        self.ram[0x286] = 1
        self.ram[0x2a6] = 1
        self.ram[0x9a] = 3
        self.ram[0xcc] = 1
        self.ram[0x16] = 0x19
        self.ram[0x37:0x39] = word(0xa000)
        self.ram[0x33:0x35] = word(0xa000)
        self.ram[0xc5] = 0x40
        self.io[0xc00] = 0x7f
        self.io[0xc01] = 0xff
        self.io[0xc02] = 0xff
        self.cbm = self.f1 = False
        self.controls = []
        self.cmd = bytearray()
        self.status = deque()
        self.reply = deque()
        self.busy = self.ack = self.state = 0
        self.cmdlog = []
        self.tx = bytearray()
        self.rx = bytearray()
        self.limits = deque()
        self.sendmax = 255
        self.closed = self.stall = self.legacy = False
        self.openError = None
        self.handle = 0
        self.ident = 0xc9
        self.inject = None
        self.timer, self.tick = 0, 0
        self.tickstep = 65536
        self.timer_enabled = False
        self.latch_irq = False
        self.pending_irq = False
        self.raster = False
        self.raster_count = 0
        self.raster_mark = -1
        self.samples, self.sid = [], []
        self.disk = bytearray()
        self.output = 0
        self.file_calls = []
        self.iec_files = {}
        self.iec_requests = []
        self.iec_input = deque()
        self.filename = b''
        self.device = self.secondary = 0
        self.keys = deque()
        self.fakeDrive = False
        self.keypress = False
        self.xkey = False
        self.lastpc = deque(maxlen=12)
        self.ram[0x801:0x801+len(prg)-2] = prg[2:]

    def __getitem__(self, a):
        if a < 0xa000:
            return self.ram[a]
        bank = self.ram[1] & 7
        if 0xd000 <= a < 0xe000 and bank >= 5:
            if a == 0xdf1c:
                if self.ack:
                    self.ack -= 1
                    return 2
                if self.busy or self.stall and self.state:
                    if self.busy:
                        self.busy -= 1
                    return 0x11
                return self.state | (0x80 if self.reply else 0) | (0x40 if self.status else 0)
            if a == 0xdf1d:
                return self.ident
            if a == 0xdf1e:
                return self.reply.popleft()
            if a == 0xdf1f:
                return self.status.popleft()
            if a == 0xdd0d:
                now = self.cpu.processorCycles // self.tickstep
                if now != self.tick:
                    self.tick = now
                    return 2
                return 0
            if a == 0xdc0d and self.latch_irq:
                v = 0x81 if self.pending_irq else 0
                self.pending_irq = False
                return v
            if a == 0xd012:
                return ((self.cpu.processorCycles//63) % 312) & 255
            if a == 0xdc01:
                pa = self.io[0xc00]
                value = self.io[0xc01]
                if not pa & 0x80:
                    if self.keypress:
                        value &= ~0x10
                    if self.cbm:
                        value &= ~0x20
                if not pa & 4 and self.xkey:
                    value &= ~0x80
                if not pa & 1 and self.f1:
                    value &= ~0x10
                return value
            assert not (0xde00 <= a <= 0xde07 or 0xdf00 <= a <= 0xdf07), hex(a)
            return self.io[a-0xd000]
        if not ROM and bank & 2 and 0xecf0 <= a < 0xed09:
            return ((a-0xecf0)*40) & 255
        if ROM:
            if a >= 0xe000 and bank & 2:
                return self.kernal_rom[a-0xe000]
            if 0xa000 <= a < 0xc000 and bank & 3 == 3:
                return self.basic[a-0xa000]
        return self.ram[a]

    def __setitem__(self, a, v):
        if 0xd000 <= a < 0xe000 and (self.ram[1] & 7) >= 5:
            if a == 0xdf1d:
                assert not self.ack and not self.state and len(self.cmd) < 896
                self.cmd.append(v)
            elif a == 0xdf1c:
                self.controls.append(v)
                if v == 1:
                    assert not self.state and not self.ack
                    c = bytes(self.cmd)
                    self.cmd.clear()
                    self.cmdlog.append(c)
                    reply, status = self.command(c)
                    self.reply, self.status = deque(reply), deque(status)
                    self.state = 0x20
                    self.busy = 3
                elif v == 2:
                    assert self.state
                    self.reply.clear()
                    self.status.clear()
                    self.state = 0
                    self.ack = 2
                elif v == 12:
                    self.state = self.busy = self.ack = 0
                    self.reply.clear()
                    self.status.clear()
                    self.cmd.clear()
                else:
                    raise AssertionError(('UCI control', v))
            elif a == 0xdc0d:
                self.timer_enabled = v == 0x81
            elif a == 0xdc0e:
                self.timer = self.cpu.processorCycles+self.io[0xc04]+1 if v and self.timer_enabled else 0
            elif 0xd400 <= a <= 0xd418:
                self.sid.append((a, v))
                if self.timer and a == 0xd418:
                    self.samples.append((self.cpu.processorCycles, v))
            assert not (0xde00 <= a <= 0xde07 or 0xdf00 <= a <= 0xdf07), hex(a)
            self.io[a-0xd000] = v
        else:
            self.ram[a] = v

    def command(self, c):
        assert c[0] == 3
        ok = b'00,OK'
        if c[1] == 7:
            assert c[-1] == 0 and c[4:-1] and 0 not in c[4:-1]
            return (b'', self.openError) if self.openError else (bytes([self.handle]), ok)
        assert c[2] == self.handle
        if c[1] == 9:
            assert len(c) == 3
            return b'', ok
        if c[1] == 0x11:
            sent = c[3:3+self.sendmax]
            self.tx.extend(sent)
            return (b'' if self.legacy else word(len(sent))), ok
        assert c[1] == 0x10 and len(c) == 5
        size = u16(c[3:])
        assert 1 <= size <= 892
        if self.inject:
            val, self.inject = self.inject, None
            return val
        if self.limits:
            size = min(size, self.limits.popleft())
        if self.rx and size:
            data = self.rx[:size]
            del self.rx[:size]
            return word(len(data))+data, ok
        if self.closed:
            return word(0), b'01,CONNECTION CLOSED BY HOST'
        return word(65535), b'02,NO DATA: 11'

    def get(self, name):
        return self.ram[self.labels[name]]

    def put(self, name, val):
        self.ram[self.labels[name]] = val

    def mem(self, name, size):
        a = self.labels[name]
        return self.ram[a:a+size]

    def return_from_call(self):
        self.cpu.pc = self.cpu.stPopWord()+1

    def kernal(self, pc):
        c, r = self.cpu, self.ram
        if pc in (0xffba,0xffbd,0xffc0,0xffc3,0xffc6,0xffc9,0xffcc,0xffcf):
            self.file_calls.append(pc)
        if pc in (0xffb1, 0xff93, 0xffae):
            r[0x90] = 0 if self.fakeDrive and r[self.labels['probeDev']] == 8 else 128
        elif pc == 0xffba:
            r[0xb8] = c.a
            self.device, self.secondary = c.x, c.y
        elif pc == 0xffbd:
            address = c.x + 256*c.y
            self.filename = bytes(r[address:address+c.a])
        elif pc == 0xffc0:
            r[0x90] = 0
            c.p &= ~1
            if self.filename.endswith(b',S,R'):
                self.iec_requests.append((self.device, self.filename, self.secondary))
                data = self.iec_files.get((self.device, self.filename[:-4]))
                if data is None:
                    r[0x90] = 128
                    c.p |= 1
                else:
                    self.iec_input = deque(data)
        elif pc == 0xffc6:
            assert c.x == r[0xb8] == 2 and self.secondary == 2
            c.p &= ~1
        elif pc == 0xffcf:
            if self.iec_input:
                c.a = self.iec_input.popleft()
                c.p &= ~1
                r[0x90] = 0 if self.iec_input else 64
            else:
                c.a = 0
                c.p |= 1
                r[0x90] = 2
            c.FlagsNZ(c.a)
        elif pc == 0xffc9:
            self.output = c.x
            c.p = (c.p | 2) & ~1
        elif pc in (0xffc3,0xffcc):
            self.output = 0
        elif pc == 0xffd2 and self.output:
            self.disk.append(c.a)
        elif pc == 0xffb7:
            c.a = r[0x90]
            c.FlagsNZ(c.a)
        elif pc == 0xf142 and self.keys:
            c.a = self.keys.popleft()
            c.FlagsNZ(c.a)
        elif ROM:
            return False
        elif pc == 0xf142:
            c.a = r[0x277] if r[0xc6] else 0
            r[0xc6] = 0
            c.FlagsNZ(c.a)
        elif pc == 0xe9c8:   # MOVLINE copies screen and color RAM
            dest = u16(r[0xd1:0xd3])
            src = 1024 + (c.a & 3)*256 + r[0xac]
            r[dest:dest+40] = r[src:src+40]
            self.io[dest+1024:dest+1064] = self.io[src+1024:src+1064]
            c.y = 255
            c.FlagsNZ(c.y)
        elif pc in (0xe50a,0xfff0,0xe544,0xe9f0,0xe9ff,0xea24):
            if pc == 0xe544:
                r[0xd9:0xf2] = bytes(0x84+(40*i//256) for i in range(25))
                r[0xd3] = r[0xd6] = 0
            elif pc == 0xe9ff:
                dest = c.x * 40
                r[1024+dest:1064+dest] = b' '*40
                self.io[2048+dest:2088+dest] = bytes([r[0x286]])*40
                c.y = 255
                c.FlagsNZ(c.y)
            elif pc in (0xe50a,0xfff0):
                r[0xd3],r[0xd6] = c.y,c.x
            row = c.x if pc in (0xe9f0,0xe9ff) else r[0xd6]
            r[0xd1:0xd3] = word(1024+row*40)
            r[0xf3:0xf5] = word(0xd800+row*40)
        elif pc not in (0xab1e,0xbdcd,0xffd2,0xe8cb):
            raise AssertionError(f'Unexpected ROM entry ${pc:04x}')
        self.return_from_call()
        return True

    def run(self, stop, limit=1_000_000):
        c = self.cpu
        if isinstance(stop, str):
            stop = self.labels[stop]
        cond = stop if callable(stop) else None
        for _ in range(limit):
            pc = c.pc
            if (cond(self) if cond else pc == stop):
                return
            if self.raster and not c.p & 4 and self.io[0x1a] & 1:
                line = c.processorCycles // 63
                if line % 312 == self.io[0x12] and line != self.raster_mark:
                    self.raster_mark = line
                    self.raster_count += 1
                    c.irq()
                    pc = c.pc
            if self.timer and c.processorCycles >= self.timer:
                self.timer += self.io[0xc04]+1
                # Optional CIA model for high-rate digi tests. An IRQ
                # asserted inside a handler remains latched until ICR is read.
                self.pending_irq = self.latch_irq or not (c.p & 4)
            if self.pending_irq and self.timer and not c.p & 4:
                if not self.latch_irq:
                    self.pending_irq = False
                c.irq()
                pc = c.pc
            if (pc >= 0xe000 and self.ram[1] & 2) or (0xa000 <= pc < 0xc000 and self.ram[1] & 3 == 3):
                if self.kernal(pc):
                    continue
            if self[pc] == 0:
                raise AssertionError(f'BRK ${pc:04x}, bank {self.ram[1]:x}, {self.lastpc}')
            self.lastpc.append(f'{pc:04x}')
            c.step()
        raise AssertionError(f'Timeout ${c.pc:04x}, bank {self.ram[1]:x}, {self.lastpc}, cmds {self.cmdlog[-3:]}')

    def boot(self):
        self.run('menuWait')
        return self

    def connect(self, address=b'BBS.TEST:6400'):
        self.keys.extend(b'\x85'+address+b'\r')
        self.run('TerminalLoop')
        return self

    def feed(self, data, limits=(), limit=1_000_000):
        self.rx.extend(data)
        self.limits.extend(limits)
        self.run(lambda b: b.cpu.pc == self.labels['IdleLoop'] and not b.rx and not b.state and not any(b.mem('rxLeft',2)),limit)

    def call(self, name, stop=0x222):
        self.cpu.pc = self.labels[name]
        self.cpu.stPushWord(stop-1)
        self.run(stop)

    def screen_lines(self):
        # Screen codes 1..26 are lowercase when VIC-II uses the mixed-case ROM.
        mixed = self.io[0x18] & 0x02
        def glyph(ch):
            code = ch & 0x7f
            if mixed and 1 <= code <= 26:
                return chr(code+96)
            return chr(code+64 if code < 32 else code)
        return [''.join(glyph(ch) for ch in self.ram[offset:offset+40])
                for offset in range(1024,2024,40)]

    def screen(self):
        print(*self.screen_lines(), sep='\n')
