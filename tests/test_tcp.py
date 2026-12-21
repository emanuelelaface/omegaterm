"""Loopback test. Only the cartridge is emulated, the server uses real TCP."""
import socket
import sys
import unittest
from concurrent.futures import ThreadPoolExecutor
from machine import ROOT, Bus, LABEL, word, u16
sys.path.insert(0,str(ROOT/'tools'))
from bench_server import measure, text_test, column_test
from test_wide import toggle, codes, rasterize, image

class TCPBus(Bus):
    client = None
    def command(self,c):
        assert c[0] == 3
        ok = b'00,OK'
        if c[1] == 7:
            assert c[4:] == b'127.0.0.1\x00'
            self.client = socket.create_connection(('127.0.0.1', u16(c[2:4])),timeout=2)
            return b'\x00',ok
        assert c[2] == 0
        if c[1] == 17:
            self.client.sendall(c[3:])
            return word(len(c)-3),ok
        if c[1] == 16:
            data = self.client.recv(u16(c[3:]))
            if not data:
                self.client.close()
                return word(0),b'01,CONNECTION CLOSED BY HOST'
            return word(len(data))+data,ok
        raise AssertionError(c)

class TestTCP(unittest.TestCase):
    def run_server(self, action, wide=False):
        with socket.socket() as server, ThreadPoolExecutor(1) as pool:
            server.settimeout(3)
            server.bind(('127.0.0.1',0))
            server.listen(1)
            def run():
                conn,_ = server.accept()
                with conn:
                    return action(conn)
            bus = TCPBus().boot()
            if wide:
                toggle(bus)
            future = pool.submit(run)
            try:
                bus.connect(f'ATD127.0.0.1:{server.getsockname()[1]}'.encode())
                bus.ram[0x2000:0x3f40] = bytes([0xab])*8000
                bus.run('NetFailure',limit=2_000_000)
                self.assertEqual(bus.cpu.a,ord('C'))
                return bus, future.result()
            finally:
                if bus.client:
                    bus.client.close()

    def test_column_check_over_tcp(self):
        for width in (40,80):
            bus,result = self.run_server(lambda c:column_test(c,False),wide=width==80)
            self.assertEqual(result[1],width)
            text = codes(bus,0,25) if width==80 else bus.ram[1024:2024]
            self.assertEqual(text[width*6-1],24)
            self.assertIn(bytes(c&63 for c in b'COLUMN TEST COMPLETE'),text)
            if width==80:
                self.assertEqual(image(bus),rasterize(bus))
                self.assertIn(bytes(c&63 for c in b'40 COLUMNS OF THE COMMODORE 64.'),text)

    def test_wide_bitmap_over_tcp(self):
        bus,result = self.run_server(lambda c:measure(c,2),wide=True)
        self.assertEqual(result[1],16000)
        self.assertEqual(image(bus),rasterize(bus))
        self.assertEqual(bus.ram[0x2000:0x3f40],(bytes(range(256))*32)[:8000])
        self.assertIn(bytes(c&63 for c in b'TEST COMPLETE'),codes(bus,0,25))

    def test_loopback(self):
        bus,result = self.run_server(lambda c: measure(c,2))
        self.assertEqual(result[1],16000)
        screen = '\n'.join(bus.screen_lines())
        self.assertIn('OMEGATERM UCI / LAN TEST',screen)
        self.assertIn('TEST COMPLETE',screen)
        self.assertIn('16000 BYTES IN',screen)
        self.assertIn('BYTES/S',screen)
        self.assertEqual(bus.ram[0x2000:0x3f40],(bytes(range(256))*32)[:8000])

    def test_text_over_tcp(self):
        bus,result = self.run_server(lambda c: text_test(c,32,pauses=(0,0.01)))
        self.assertEqual(result[1],32)
        self.assertEqual(bus.ram[0x2000:0x3f40], bytes([0xab])*8000)
        self.assertIn('TEXT TEST COMPLETE','\n'.join(bus.screen_lines()))

if __name__ == '__main__':
    unittest.main(verbosity=2)
