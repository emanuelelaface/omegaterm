"""The $89 player: real 6510 code, every interval measured, against an Ultimate
that behaves like command_protocol.vhd and a server that waits for credits."""
import random
import re
import unittest
from collections import Counter, deque
from py65.devices.mpu6502 import MPU
from py65.disassembler import Disassembler
from machine import Bus, LABEL
from test_wide import UPPER, codes, toggle, upper
from test_sid_digi import encode, payload

PERIOD = 32
RECORD = 512
EMPTY = LABEL['hfEmpty']
ASK = b'\xff\xa3\x89\xfe'
START = b'\xff\x89\x00'


class Live(Bus):
    """Replies take time. Past the end of one the data register reads as 0."""
    latency = 500
    released = 0                # cycles from the reply to the release of the command
    accepting = 0               # cycles to forget the acknowledge, in old firmware
    clock = 1                   # CPU speed in MHz
    down = ()                   # keys held, as (row, column)

    def __init__(self):
        super().__init__()
        self.dac = []
        self.network = deque()  # (cycle, bytes) on their way to the Ultimate
        self.server = None
        self.reply_at = self.release_at = self.idle_at = 0
        self.timer_a = None

    def __getitem__(self, a):
        if 0xd000 <= a < 0xe000 and (self.ram[1] & 7) >= 5:
            now = self.cpu.processorCycles
            if a == 0xdf1c:
                if not self.state:
                    return 2 if now < self.idle_at else 0
                if now < self.reply_at:
                    return 0x11
                return self.state | (now < self.release_at) | bool(self.reply) << 7 | bool(self.status) << 6
            if a == 0xdf1e:
                assert now >= self.reply_at
                return self.reply.popleft() if self.reply else 0
            if a == 0xdc05 and self.timer_a is not None:
                return max(0, 65535 - (now + 3 - self.timer_a) // self.clock) >> 8
            if a == 0xdc01:
                value = super().__getitem__(a)
                for row, column in self.down:
                    if not self.io[0xc00] & 1 << row:
                        value &= ~(1 << column)
                return value
        return super().__getitem__(a)

    def __setitem__(self, a, v):
        if 0xd000 <= a < 0xe000 and (self.ram[1] & 7) >= 5:
            now = self.cpu.processorCycles
            if a in (0xdf1c, 0xdf1d) and v != 12:
                if a == 0xdf1d or v == 1:
                    assert not self.state and now >= self.idle_at, 'the last command is not over'
                else:
                    assert v == 2 and self.state and now >= self.reply_at
            if a == 0xd418:
                self.dac.append((now, v))
            if a == 0xdc0e and v == 0x19:
                self.timer_a = now + 3
        super().__setitem__(a, v)
        if 0xd000 <= a < 0xe000 and (self.ram[1] & 7) >= 5 and a == 0xdf1c:
            self.busy = self.ack = 0
            if v == 1:
                self.reply_at = now + (self.latency() if callable(self.latency) else self.latency)
                self.release_at = self.reply_at + self.released
            elif v == 2:
                self.idle_at = max(now + self.accepting, self.release_at)

    def command(self, c):
        self.receive()
        reply = super().command(c)
        if c[1] == 0x11 and self.server:
            self.server(bytes(c[3:]))
        return reply

    def receive(self):
        while self.network and self.network[0][0] <= self.cpu.processorCycles:
            self.rx.extend(self.network.popleft()[1])


class Server:
    """Sends whole records, at most 24 more than the credits received."""
    def __init__(self, bus, samples, after=b'', window=24):
        self.samples = bytearray(samples.ljust(-(-len(samples)//RECORD)*RECORD, b'\x77'))
        self.samples[-1] = 0xf0
        self.wire = bytearray()
        for i in range(0, len(self.samples), RECORD):
            half = self.samples[i:i+256], self.samples[i+256:i+512]
            self.wire += bytes(b for pair in zip(*half) for b in pair)
        self.bus, self.window, self.after = bus, window, after
        self.answer, self.sent, self.credits, self.stops, self.ended = None, 0, [], 0, 0
        bus.server = self
        bus.dac.clear()

    def __call__(self, data):
        if self.ended:
            return
        for v in data:
            if self.answer is None:
                self.answer = v
                if not v:
                    self.ended, self.window = 1, 0
                    self.bus.rx.extend(b'\xfe'+self.after)
            elif v == 0:
                self.ended += 1
                self.bus.rx.extend(b'\xfe'+self.after)
            elif v == 255:
                self.stops += 1
                if self.sent < len(self.wire):
                    self.deliver(bytes(RECORD-1)+b'\xf0')
                    self.sent = len(self.wire)
            else:
                self.credits.append(v)
                self.window += 4
        while self.window and self.sent < len(self.wire):
            self.deliver(self.wire[self.sent:self.sent+RECORD])
            self.sent += RECORD
            self.window -= 1

    def deliver(self, data):
        self.bus.rx.extend(data)


def prepare(pal=1, old=False, wide=False):
    b = Live()
    b.ram[0x2a6] = pal
    b.io[0x41b] = 3 if old else 2
    b.boot()
    if wide:
        toggle(b)
    return b.connect()


def noise(size, seed=1):
    rng = random.Random(seed)
    return bytes(rng.randrange(0xf0) for _ in range(size))


def finish(b, server, limit=20_000_000):
    def idle(m):
        m.receive()
        return server.ended and m.cpu.pc == LABEL['IdleLoop'] and not m.rx and not m.state
    b.run(idle, limit)


def play(b, samples, after=b'', limits=()):
    server = Server(b, samples, after)
    b.limits.clear()
    b.limits.extend(limits)
    b.rx.extend(START)
    finish(b, server)
    return server


class Hifi(unittest.TestCase):
    def heard(self, b, server, silences=0, rare=0):
        """All the samples of the server, in order and on time.

        The output begins with the zeroes of the SID setup and ends with the
        sample repeated after the last page and the ones of the cleanup. Before a
        silence one sample can be there twice. Returns where the silences are."""
        out = b.dac[2:]
        values, gaps, at = bytearray(), Counter(), []
        for i, (t, v) in enumerate(out):
            if len(values) == len(server.samples):
                break
            gap = t-out[i-1][0] if i else PERIOD
            if gap > 20000 or gap > PERIOD and rare and gap < 20000:
                at.append(i)
                if gap > 20000 and values[-1] in (values[-2], v):
                    values.pop()
            else:
                gaps[gap] += 1
            values.append(v)
        self.assertEqual(values, server.samples)
        self.assertEqual(set(gaps), {PERIOD})
        self.assertEqual(len(at) if not rare else min(len(at), rare), silences if not rare else rare)
        self.assertEqual(out[i][1], 0xf0)
        self.assertEqual(b.dac[-1][1], 15)
        self.assertEqual(server.ended, 1)
        self.assertEqual((b.get('connected'), b.io[0x11] & 16), (1, 16))
        return at

    def test_branches_stay_in_their_page(self):
        # A taken branch to another page would take 4 cycles instead of 3.
        b = Bus().boot()
        cpu = MPU(memory=b)
        dis = Disassembler(cpu)
        pc, seen = LABEL['hfPlay'], 0
        while pc < LABEL['playHifi']:
            if pc == LABEL['hfPages']:
                pc = LABEL['hfDoRead']
            size, text = dis.instruction_at(pc)
            branch = re.match(r'(B\w\w) \$([0-9a-f]{4})$', text)
            if branch and branch[1] not in ('BRK', 'BIT'):
                seen += 1
                # Some leave the timed code for good: a key, the end, a silence.
                if int(branch[2], 16) not in [LABEL[n] for n in (
                        'hfDry', 'hfHalf', 'hfKey', 'hfReturn', 'hfEnded', 'hfBusy', 'hfFree', 'hfTooMuch')]:
                    self.assertEqual(int(branch[2], 16) >> 8, (pc+2) >> 8, text)
            pc += size
        self.assertEqual(pc, LABEL['playHifi'])
        self.assertGreater(seen, 20)

    def test_every_interval(self):
        rng = random.Random(2)
        cases = ((1, False, 60), (0, True, 500), (1, True, 2000), (0, False, 4000),
                 (1, False, lambda: rng.randrange(100, 5000)), (0, False, lambda: rng.randrange(40, 900)))
        for i, (pal, old, latency) in enumerate(cases):
            with self.subTest(pal=pal, old=old, latency=latency):
                b = prepare(pal, old, wide=i & 1)
                b.latency = latency
                table, image = b.mem('petTable', 256), b.ram[0x9000:0x9400]
                server = play(b, noise(RECORD*90-77*i, i), b'ABC'+ASK+b'\xff\xa3\x88\xfe')
                self.assertEqual(server.answer, 0x60 | (not pal) | old << 7)
                self.assertEqual(b.tx[-3:], bytes((0, 1, 128)))
                self.heard(b, server)
                # The first credit comes while the ring fills, then it stays full.
                self.assertEqual(server.credits[0], EMPTY)
                self.assertEqual(len(server.credits), (len(server.samples)//RECORD-1)//4)
                self.assertGreaterEqual(min(server.credits[1:]), EMPTY+3)
                self.assertEqual(b.mem('petTable', 256), table)
                self.assertEqual(b.ram[LABEL['muHeader']:0xfffa], Bus().boot().ram[LABEL['muHeader']:0xfffa])
                for reg, value in ((0xd404, 0x49), (0xd40b, 0x49), (0xd412, 0x49), (0xd415, 255), (0xd416, 255), (0xd417, 3)):
                    self.assertIn((reg, value), b.sid)
                if i & 1:
                    self.assertEqual(codes(b)[:3], bytes((1, 2, 3)))

    def test_short_streams(self):
        for n in (1, 511, 512, 513, 1500, 2048, 2560, 2561, 4000):
            with self.subTest(samples=n):
                b = prepare()
                self.heard(b, play(b, noise(n)))

    def test_partial_replies(self):
        rng = random.Random(3)
        sizes = [rng.choice((512, 436, 76, 2, 90, 254, 256, 258, 510, 0, 0)) for _ in range(300)]
        b = prepare(wide=True)
        self.heard(b, play(b, noise(RECORD*80), b'OK', sizes))
        self.assertEqual(codes(b)[:2], bytes((15, 11)))

    def test_split_pairs(self):
        # A segment can also end in the middle of a pair. The sound waits for
        # the other byte, but nothing gets out of place.
        rng = random.Random(4)
        sizes = [512]*14+[77, 1, 511, 0, 435, 512, 3, 0, 0, 200]+[512]*9+[rng.randrange(1, 512) for _ in range(20)]
        b = prepare()
        at = self.heard(b, play(b, noise(RECORD*80), b'', sizes), rare=8)
        self.assertLess(len(at), 30)

    def test_older_firmware(self):
        # Before 2025-07 a command could be released after its reply, before
        # 2021 an acknowledge took a while. Never start the next one too soon,
        # even if the sound has to wait.
        for released, accepting in ((60, 0), (0, 60), (900, 0), (0, 300)):
            with self.subTest(released=released, accepting=accepting):
                b = prepare()
                b.released, b.accepting = released, accepting
                server = play(b, noise(RECORD*40))
                self.heard(b, server, rare=max(released, accepting) > 60)

    def test_network_stall(self):
        b = prepare()
        server = Server(b, noise(RECORD*70), b'X')
        late = 0
        def deliver(data):
            nonlocal late
            late += 1
            b.network.append((b.cpu.processorCycles+(400000 if late in range(40, 64) else 0), data))
        server.deliver = deliver
        b.rx.extend(START)
        finish(b, server)
        at = self.heard(b, server, silences=1)
        self.assertEqual(at[0] % 256, 1)
        # The server can tell: no page was ready when a credit was sent.
        self.assertEqual(server.credits.count(EMPTY), 2)

    def test_stop_keys(self):
        for pal, wide, key, at in ((1, False, (7, 4), 30), (0, True, (2, 7), 5000), (1, True, (7, 4), 9001)):
            with self.subTest(pal=pal, wide=wide, key=key, at=at):
                b = prepare(pal, wide=wide)
                server = Server(b, noise(RECORD*200), b'\x93MAIN'+ASK)
                b.rx.extend(START)
                b.run(lambda m: len(m.dac) > at)
                b.down = [key]
                since = b.cpu.processorCycles
                b.run(lambda m: server.stops)
                self.assertLess(b.cpu.processorCycles-since, 20000)
                last = len(b.dac)
                b.run(lambda m: server.ended or m.cpu.processorCycles-since > 150000)
                b.down = []
                finish(b, server)
                self.assertLess(b.cpu.processorCycles-since, 600000)
                self.assertLess(len(b.dac)-last, 6)
                self.assertEqual(b.tx[-2:], b'\0\x01')
                self.assertEqual(b.ram[0xc5], 60 if key == (7, 4) else 23)
                if wide:
                    self.assertEqual(codes(b)[:4], bytes((13, 1, 9, 14)))
                server = play(b, noise(RECORD*7))
                self.heard(b, server)

    def test_stop_before_the_first_record(self):
        # A radio station can take seconds to answer.
        b = prepare()
        server = Server(b, noise(RECORD*9), b'OK')
        server.window = 0
        b.rx.extend(START)
        b.run(lambda m: server.answer and m.cpu.processorCycles > 3_000_000)
        b.down = [(7, 4)]
        b.run(lambda m: server.stops)
        b.down = []
        finish(b, server)
        self.assertEqual(b.ram[0x400:0x402], bytes((15, 11)))
        self.assertEqual({v for _, v in b.dac}, {0, 15})

    def test_other_keys(self):
        # C is in the row of X and the column of SPACE, RUN/STOP the other way.
        for key in ((2, 4), (7, 7), (7, 5), (0, 4), (7, 0)):
            with self.subTest(key=key):
                b = prepare()
                server = Server(b, noise(RECORD*30))
                b.rx.extend(START)
                b.run(lambda m: len(m.dac) > 3000)
                b.down = [key]
                b.run(lambda m: len(m.dac) > 6000)
                b.down = []
                finish(b, server)
                self.assertEqual(server.stops, 0)
                self.heard(b, server, rare=key not in ((0, 4), (7, 0)))

    def test_menu_key_and_closed_connection(self):
        for closed in (False, True):
            with self.subTest(closed=closed):
                b = prepare()
                table = b.mem('petTable', 256)
                server = Server(b, noise(RECORD*80))
                b.rx.extend(START)
                b.run(lambda m: len(m.dac) > 4000)
                if closed:
                    server.stops = 1
                    b.closed = True
                    b.keys.append(13)
                    b.run(lambda m: m.cpu.pc == LABEL['NetFailure'])
                    self.assertEqual(chr(b.cpu.a), 'C')
                    b.run('menuWait')
                    b.closed = False
                else:
                    b.down = [(7, 5), (0, 4)]
                    b.run('menuWait')
                    b.down = []
                self.assertEqual(b.get('connected'), 0)
                b.server = None
                b.rx.clear()
                b.connect()
                self.assertEqual(b.mem('petTable', 256), table)
                self.heard(b, play(b, noise(RECORD*9)))

    def test_silent_server(self):
        b = prepare()
        server = Server(b, noise(RECORD*30))
        server.deliver = lambda data: server.sent < RECORD*20 and b.rx.extend(data)
        b.rx.extend(START)
        b.run('NetFailure', 30_000_000)
        self.assertEqual(chr(b.cpu.a), 'T')
        self.assertAlmostEqual(b.cpu.processorCycles/985248, 16, delta=2)

    def test_refused(self):
        # A program loaded over the player, or a CPU that is not at 1 MHz. The
        # interrupt player is still there.
        for fast in (False, True):
            with self.subTest(fast=fast):
                b = prepare()
                if fast:
                    b.clock = 2
                else:
                    b.feed(b'\xff\x80\0\x8f\x82\0\x02'+bytes(512)+b'\xfe')
                    self.assertEqual(b.get('columns'), 64)
                server = play(b, noise(RECORD), b'OK')
                self.assertEqual(server.answer, 0)
                self.assertEqual(b.ram[0x400:0x402], bytes((15, 11)))
                b.server = None
                data = payload(3)
                b.latch_irq = True
                b.samples.clear()
                b.feed(encode(data))
                self.assertEqual(bytes(v for _, v in b.samples), data[:-1]+data[-2:-1])

    def test_font_made_in_memory(self):
        # The player has the place of the font with capitals and graphics.
        b = prepare(wide=True)
        self.assertEqual(upper(b), UPPER)
        play(b, noise(RECORD*6))
        b.feed(b'\xff\x83'+bytes([0x54])*1100+b'\0\xfe')
        self.assertEqual(upper(b), UPPER)


if __name__ == '__main__':
    unittest.main()
