"""Run both split IRQ handlers of the assembled PRG with varying IRQ latency.

Time the final bus access of absolute loads and stores. The interval ends at
the start of the first text badline. This fixture has no VIC pixel pipeline.
"""
import unittest
from machine import Bus, LABEL, u16
from test_wide import toggle


class Raster(Bus):
    clocks = 63
    writes = None

    def __getitem__(self, a):
        if a == 0xd012 and self.writes is not None:
            return ((self.cpu.processorCycles + 3) // self.clocks) & 255
        return super().__getitem__(a)

    def __setitem__(self, a, v):
        if self.writes is not None and a in (0xd011,0xd016,0xd018,0xd021,0xdd00):
            # Report VIC cycles numbered from one.
            self.writes[a] = (self.cpu.processorCycles + 4, v)
        super().__setitem__(a, v)


class TestSplit(unittest.TestCase):
    def test_two_part_split_update(self):
        b = Raster().boot().connect()
        b.feed(bytes([255,0xb3,0x8a,0x62,254]))
        b.cpu.pc = LABEL['Irq']
        b.run('KRNIRQ')
        b.cpu.pc = LABEL['IdleLoop']
        b.rx.extend(bytes([255,0xb3,16]))
        b.run(lambda m: not m.rx and m.cpu.pc == LABEL['netRead'])
        self.assertEqual((b.get('WTOP'),b.get('SPLITRST'),b.get('VMODE')),(10,128,24))
        b.feed(bytes([0x19,254]))
        self.assertEqual((b.get('WTOP'),b.get('SPLITRST'),b.get('VMODE')),(16,176,8))
        self.assertEqual(b.get('activeSplit'),128)
        b.cpu.pc = LABEL['Irq']
        b.run('KRNIRQ')
        self.assertEqual(b.get('activeSplit'),176)

    def test_fixed_boundary(self):
        for wide in (False, True):
            b = Raster().boot()
            if wide:
                toggle(b)
            b.connect()
            for row, mode in ((1,0), (10,128), (16,0), (24,128)):
                b.feed(bytes([255,0xb3,mode|row,0x62,254]))
                b.cpu.pc = LABEL['Irq']
                b.run('KRNIRQ')
                edge = 50 + 8*row  # last visible bitmap line
                self.assertEqual(b.io[0x12],edge-3)
                self.assertEqual(b.io[0x11],0x3b)
                self.assertEqual(b.io[0x16],24 if mode else 8)
                self.assertEqual(b.io[0x18],0x18)
                self.assertEqual(b.io[0x21] & 15,2)
                vector = u16(b.ram[0x314:0x316])
                self.assertEqual(vector,LABEL['wBottomIrq' if wide else 'IrqB3'])
                for clocks in (63,65):
                    b.clocks = clocks
                    for delay in (*range(38,52), 78, 118, 155):
                        with self.subTest(wide=wide,row=row,clocks=clocks,delay=delay):
                            b.io[0xd00] = 0xb7
                            b.writes = {}
                            b.cpu.processorCycles = (edge-3)*clocks + delay
                            b.cpu.pc = vector
                            b.run('IRQEXIT',limit=180)
                            reg = 0xdd00 if wide else 0xd018
                            cycle, val = b.writes[reg]
                            self.assertEqual(val,0xb5 if wide else 0x16)
                            self.assertGreaterEqual(cycle-edge*clocks,59 if wide else 55)
                            self.assertLessEqual(cycle-edge*clocks,65 if wide else 61)
                            if not wide:
                                self.assertEqual(b.writes[0xd011][1],0x1b)
                                self.assertEqual(b.writes[0xd021][1],6)
                            self.assertEqual(b.writes[0xd016][1],8)
                            self.assertLessEqual(max(t for t,v in b.writes.values()),
                                                 (edge+1)*clocks+12)
                            self.assertEqual(b.io[0x12],251)
                            self.assertEqual(u16(b.ram[0x314:0x316]),LABEL['Irq'])
                            b.writes = None
                b.cpu.pc = LABEL['IdleLoop']
