#!/usr/bin/env python3
"""Test text stability or transfer speed with OmegaTerm UCI over a LAN."""
import argparse
import socket
import time

ID_QUERY = b'\xff\xa2\xfe'
NET_QUERY = b'\xff\xa4\x02\xfe'
ACK_QUERY = b'\xff\xa3\x82\xfe'

def read_exact(conn, size):
    buf = bytearray()
    while len(buf) < size:
        packet = conn.recv(size-len(buf))
        if not packet:
            raise ConnectionError("The terminal closed the connection.")
        buf += packet
    return bytes(buf)

def handshake(conn):
    conn.settimeout(45)
    conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    conn.sendall(ID_QUERY)
    ident = read_exact(conn, 24)
    if not ident.startswith(b'RTOMEGATERM') or ident[22:] != bytes((0,8)):
        raise ValueError(f"Unexpected terminal ID {ident!r}")
    conn.sendall(NET_QUERY)
    if read_exact(conn,2) != b'\x01\x00':
        raise ValueError("The terminal did not report a network connection.")
    return ident[2:22].decode('ascii').strip()


def column_test(conn, wait_for_key=True):
    """Check the negotiated width, last column, automatic wrap and cursor positioning."""
    ident = handshake(conn)
    conn.sendall(b'\xff\xa4\x01\xfe')
    reply = read_exact(conn, 3)
    if reply not in (bytes([2,40,25]), bytes([2,80,25])):
        raise ValueError(f'Unexpected text dimensions {reply!r}')
    width = reply[1]
    def check(col,row):
        conn.sendall(b'\xff\xb4\xfe')
        actual = read_exact(conn, 2)
        if actual != bytes([col,row]):
            raise ValueError(f'Cursor returned {tuple(actual)}, expected {(col,row)}.')
    def at(x,y):
        return bytes([255,176,x,y])

    conn.sendall(b'\x93\x8e\x9fOMEGATERM UCI 1.0 / COLUMN TEST\r\x05' +
                 f'NEGOTIATED {width} X 25'.encode('ascii') + at(0,3))
    conn.sendall(b'1234567890'*(width//10))
    check(0,4)
    conn.sendall(at(width-1,5))
    check(width-1,5)
    conn.sendall(b'X')
    check(0,6)
    conn.sendall(at(0,7) + b'\x9fWRAP AND RIGHT EDGE OK\r\x05')
    if width == 80:
        conn.sendall(b'THIS SENTENCE EXTENDS BEYOND THE ORIGINAL 40 COLUMNS OF THE COMMODORE 64.\r')
    # Show the report until a key is pressed on a physical machine.
    conn.sendall(b'\r\x99COLUMN TEST COMPLETE\r\x05')
    if wait_for_key:
        conn.sendall(b'PRESS A KEY TO CLOSE\r')
        conn.settimeout(120)
        read_exact(conn,1)
    return ident,width


def text_test(conn, rounds, pauses=(0.05, 0.25, 0.1, 0.6, 1.5)):
    """Exercise reads after idle gaps and verify the cursor after each line."""
    ident = handshake(conn)
    conn.sendall(b'\x93\x8e\x9fOMEGATERM UCI / TEXT TEST\r\r\x05')
    start = time.perf_counter()
    for i in range(rounds):
        delay = pauses[i % len(pauses)]
        time.sleep(delay)
        line = f'LINE {i+1}/{rounds}  IDLE {delay:.2f} S'.encode('ascii')
        try:
            conn.sendall(line + b'\xff\xb4\xfe')
            pos = read_exact(conn, 2)
        except OSError as exc:
            raise ConnectionError(f'Line {i+1} of {rounds}. {exc}') from exc
        expected = bytes((len(line),min(i+2,24)))
        if pos != expected:
            raise ValueError(f'Line {i+1} returned cursor {tuple(pos)}, expected {tuple(expected)}.')
        conn.sendall(b'\r')
    elapsed = time.perf_counter() - start
    conn.sendall(b'\x99TEXT TEST COMPLETE\r\x05' + f'{rounds} LINES CHECKED\r'.encode('ascii'))
    return ident, rounds, elapsed


def measure(conn, rounds):
    ident = handshake(conn)
    # Use the bitmap area, with the C64 screen in text mode. The reply to
    # A3 can only arrive after the terminal has consumed every payload.
    pattern = (bytes(range(256))*32)[:8000]
    packet = b'\xff\x81\x10\x82'+len(pattern).to_bytes(2,'little')+pattern+b'\xfe'
    conn.sendall(b'\x93\x8e\x9fOMEGATERM UCI / LAN TEST\r\r\x05'+
                 b'TURBO56K 0.8 OK\rUCI NETWORK OK\r\r'+
                 f'RECEIVING {rounds} X 8000 BYTES\r'.encode('ascii')+ACK_QUERY)
    if read_exact(conn,1) != b'\x02':
        raise ValueError("The terminal does not support memory transfers.")
    start = time.perf_counter()
    for _ in range(rounds):
        conn.sendall(packet)
    conn.sendall(ACK_QUERY)
    if read_exact(conn,1) != b'\x02':
        raise ValueError("Invalid reply after the final block.")
    elapsed = time.perf_counter()-start
    size = rounds*len(pattern)
    result = f'{size} BYTES IN {elapsed:.3f} S\r{size/elapsed:,.0f} BYTES/S'.replace(',', ' ')
    conn.sendall(b'\r\x99TEST COMPLETE\r\x05'+result.encode('ascii')+b'\r\r')
    return ident, size, elapsed

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--bind', default='127.0.0.1', help='IPv4 address of this computer (default 127.0.0.1)')
    parser.add_argument('--port', type=int, default=6400, help='TCP port (default 6400)')
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--columns', action='store_true', help='check the active width and right edge')
    mode.add_argument('--text-test', type=int, metavar='LINES',
                      help='check text and idle polling for 1 to 100000 lines')
    mode.add_argument('--blocks', type=int, default=16, help='number of 8000-byte blocks (default 16)')
    args = parser.parse_args()
    if not 1 <= args.blocks <= 128 or not 1 <= args.port <= 65535:
        parser.error('Choose 1 to 128 blocks and a port from 1 to 65535.')
    if args.text_test is not None and not 1 <= args.text_test <= 100000:
        parser.error('Choose 1 to 100000 lines.')
    with socket.socket() as server:
        server.setsockopt(socket.SOL_SOCKET,socket.SO_REUSEADDR,1)
        server.bind((args.bind,args.port))
        server.listen(1)
        print(f'Listening on {args.bind}:{args.port}',flush=True)
        conn, peer = server.accept()
        with conn:
            print('Connected to',peer[0])
            if args.columns:
                ident, width = column_test(conn)
                print(f'{ident} | {width} columns | wrap and right edge OK')
                return
            if args.text_test:
                print(f'Checking {args.text_test} lines. Leave the C64 keyboard idle.',flush=True)
                ident, lines, seconds = text_test(conn, args.text_test)
                print(f'{ident} | {lines} cursor checks passed in {seconds:.3f} s')
                return
            ident, size, seconds = measure(conn,args.blocks)
            print(f'{ident} | {size} bytes in {seconds:.3f} s | {size/seconds:.0f} bytes/s')

if __name__ == '__main__':
    try:
        main()
    except (OSError,ValueError) as error:
        raise SystemExit(f'Test stopped. {error}')
