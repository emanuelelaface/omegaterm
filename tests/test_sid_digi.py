"""Feed the assembled 6510, including the actual UCI driver and command parser."""
import unittest
from machine import Bus, LABEL
from test_wide import toggle, codes

def payload(n):
    # Both command bytes are legal inside the data. Use a reserved FF
    # only at the end of the last record.
    record = bytes(range(256))*2 + bytes(reversed(range(256)))
    return record*n

def prepare(pal=1, old=False, wide=False):
    b = Bus()
    b.latch_irq = True
    b.ram[0x2a6] = pal
    b.io[0x41b] = 3 if old else 2
    b.boot()
    if wide:
        toggle(b)
    return b.connect()

def encode(data, fast=1):
    return bytes([255,0x88 if fast==2 else 0x87,fast])+data[:-1]+b'\xff\xfe'

class Digi(unittest.TestCase):
    def test_timing_and_profile(self):
        for pal, old, fast, period in ((1,False,1,62), (0,True,1,64), (0,False,0,93), (1,True,0,89)):
            with self.subTest(pal=pal,old=old,fast=fast):
                b = prepare(pal, old)
                data = payload(9)
                before = b.mem('petTable', 256)
                basic = b.ram[0x2d:0x2f]
                b.feed(b'\xff\xa3\x87\xfe'+encode(data,fast)+b'\xff\xa3\x82\xfe')
                self.assertEqual(b.tx,bytes([1,period | (128 if old else 0)])+bytes([1])*8+b'\0\x02')
                self.assertEqual(b.mem('petTable',256),before)
                self.assertEqual(b.ram[0x2d:0x2f],basic)
                self.assertEqual(bytes(v for _,v in b.samples),data[:-1]+data[-2:-1])
                gaps = [v[0]-u[0] for u,v in zip(b.samples,b.samples[1:])]
                self.assertLess(max(gaps),period+25)
                self.assertAlmostEqual(sum(gaps)/len(gaps),period,places=2)
                self.assertEqual(b.timer,0)
                self.assertEqual(b.get('connected'),1)
                self.assertTrue(all(c[0]==3 and c[1] in (7,16,17) for c in b.cmdlog))
                for reg in (0xd404,0xd40b,0xd412):
                    self.assertIn((reg,0x49),b.sid)
                for reg in (0xd415,0xd416):
                    self.assertIn((reg,0xff),b.sid)
                self.assertIn((0xd417,3),b.sid)

    def test_fragmented_wide_and_fallback(self):
        b = prepare(wide=True)
        data = payload(5)
        b.feed(encode(data)+b'ABCDEF\xff\x83\x12\x00\xfe\xff\xa3\x82\xfe',
               [2,0,1,1,0,99,500,0,2,200,40,120,7,33,1])
        self.assertEqual(b.tx[-2:],bytes([0,2]))
        self.assertEqual(bytes(v for _,v in b.samples),data[:-1]+data[-2:-1]+b'\x02\x01')
        self.assertEqual(codes(b)[:6],bytes(range(1,7)))

    def test_short_and_cancel(self):
        b = prepare()
        data = payload(1)
        b.feed(encode(data)+b'ABC')
        self.assertEqual(len(b.samples),768)
        self.assertEqual(b.tx,bytes([62,0]))
        b.keypress=True
        b.feed(encode(payload(5))+b'\xff\xa3\x82\xfe',[3,1,99,0,0,28])
        self.assertEqual(len(b.samples),768)
        self.assertEqual(b.tx[-4:],bytes([62,255,0,2]))
        self.assertEqual(b.timer,0)

    def test_stop_during_playback_with_pending_records(self):
        # A stop during prebuffering misses the stuck CIA polling path.
        # Have the server leave a whole window of records plus the menu.
        for pal, wide, fast, key in ((1,False,2,'xkey'), (0,True,2,'keypress'),
                                     (1,True,1,'xkey'), (0,False,1,'keypress')):
            with self.subTest(pal=pal,wide=wide,profile=fast,key=key):
                b = prepare(pal,wide=wide)
                b.feed(b'\xff\xb3\x8a\x26\xfe')
                b.rx.extend(encode(payload(12),fast))
                b.rx.extend(b'\xff\xb3\0\0\x90\0\0\0\xfe\x93MAIN\xff\xa3\x82\xfe')
                b.run(lambda m: len(m.samples)>260 and m.get('pcmReady')>=3
                      and m.cpu.pc==LABEL['digiLoop'])
                self.assertTrue(b.timer and b.get('pcmRunning'))
                setattr(b,key,True)
                b.run(lambda m: 255 in m.tx,limit=200000)
                setattr(b,key,False)
                count = len(b.samples)
                b.feed(b'',limit=500000)
                self.assertEqual(len(b.samples),count)
                self.assertEqual(b.tx.count(255),1)
                self.assertEqual(b.tx[-3:],bytes([255,0,2]))
                self.assertEqual((b.timer,b.get('pcmReady'),b.get('pcmRunning')),(0,0,0))
                self.assertEqual((b.get('connected'),b.get('WTOP')),(1,0))
                self.assertTrue(b.io[0x11] & 16)
                if wide:
                    self.assertEqual(codes(b)[:4],bytes([13,1,9,14]))
                b.feed(encode(payload(1),fast))
                self.assertEqual(len(b.samples),count+768)

    def test_stall_and_resume(self):
        b = prepare()
        data = payload(6)
        b.rx.extend(encode(data)[:3+2*768])
        b.run(lambda m: len(m.samples)==1536 and not m.timer)
        b.feed(encode(data)[3+2*768:]+b'\xff\xa3\x82\xfe')
        self.assertEqual(bytes(v for _,v in b.samples),data[:-1]+data[-2:-1])
        self.assertEqual(b.tx[-2:],bytes([0,2]))

    def test_escape_and_reconnect(self):
        b = prepare()
        before = b.mem('petTable',256)
        b.rx.extend(encode(payload(5))[:3+2*768])
        b.run(lambda m: len(m.samples)>96)
        b.cbm = b.f1 = True
        b.run('menuWait')
        self.assertEqual(b.get('connected'),0)
        b.cbm = b.f1 = False
        b.connect()
        self.assertEqual(b.mem('petTable',256),before)
        b.feed(b'\xff\xa3\x87\xfe')
        self.assertEqual(b.tx[-1],1)

    def test_high_profile_pal_ntsc(self):
        for pal, period in ((1,45),(0,46)):
            with self.subTest(pal=pal):
                b = prepare(pal)
                data = payload(24)
                b.feed(b'\xff\xa3\x88\xfe'+encode(data,2)+b'\xff\xa3\x82\xfe')
                self.assertEqual(b.tx,bytes([1,period])+bytes([1])*23+b'\0\x02')
                self.assertEqual(bytes(v for _,v in b.samples),data[:-1]+data[-2:-1])
                gaps = [v[0]-u[0] for u,v in zip(b.samples,b.samples[1:])]
                self.assertLess(max(gaps),period*3)
                self.assertLess(abs(sum(gaps)/len(gaps)-period),0.75)
                self.assertEqual(b.timer,0)
                self.assertEqual(b.get('connected'),1)

    def test_high_profile_fragment_recovery(self):
        # Repeated small UCI replies can outrun the producer. There must
        # never be unread/uninitialized samples, a stuck timer or lost suffix.
        b = prepare(wide=True)
        data = payload(9)
        b.feed(encode(data,2)+b'ABCDEF\xff\xa3\x82\xfe',[173]*60)
        self.assertEqual(bytes(v for _,v in b.samples),data[:-1]+data[-2:-1])
        self.assertEqual(b.tx[-2:],bytes([0,2]))
        self.assertEqual(codes(b)[:6],bytes(range(1,7)))
        self.assertEqual(b.timer,0)

    def test_high_cancel(self):
        b = prepare()
        b.keypress=True
        b.feed(encode(payload(5),2)+b'\xff\xa3\x82\xfe',[256]*30)
        self.assertIn(255,b.tx)
        self.assertEqual(b.tx[-2:],bytes([0,2]))
        self.assertEqual(b.timer,0)
