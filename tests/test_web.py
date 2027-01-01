"""The web gateway must only call listed BBSes, and never this network by mistake."""
import csv
import importlib.util
import os
import socket
import sys
import types
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parent.parent
FULL = ROOT / 'directory/boards.csv'
HOME = 'omegabbs.scumm.it:6400'


def plugin(source, local=''):
    """Load web/boards.py. websockify is only needed on the web server."""
    base = types.ModuleType('websockify.token_plugins')
    base.BasePlugin = type('BasePlugin', (), {'__init__': lambda self, src: setattr(self, 'source', src)})
    spec = importlib.util.spec_from_file_location('web_boards', ROOT / 'web/boards.py')
    module = importlib.util.module_from_spec(spec)
    with mock.patch.dict(sys.modules, {'websockify': types.ModuleType('websockify'), base.__name__: base}), \
            mock.patch.dict(os.environ, LOCAL_BOARDS=local):
        spec.loader.exec_module(module)
    return module.Boards(source)


def resolves_to(address):
    return mock.patch('socket.gethostbyname', return_value=address)


class Gateway(unittest.TestCase):
    def setUp(self):
        self.addCleanup(socket.setdefaulttimeout, socket.getdefaulttimeout())

    def test_only_listed_addresses(self):
        boards = plugin(FULL)
        with resolves_to('8.8.8.8') as lookup:
            for row in csv.DictReader(FULL.read_text('utf-8').splitlines()):
                self.assertEqual(boards.lookup(row['address']), ['8.8.8.8', row['address'].rsplit(':', 1)[1]])
            lookup.reset_mock()
            for token in ('omegabbs.scumm.it:22', 'omegabbs.scumm.it', '127.0.0.1:22', 'address', '', None):
                self.assertIsNone(boards.lookup(token), token)
            lookup.assert_not_called()

    def test_listed_name_cannot_point_into_this_network(self):
        boards = plugin(FULL)
        for address in ('127.0.0.1', '10.0.0.1', '192.168.212.1', '169.254.169.254', '0.0.0.0'):
            with resolves_to(address):
                self.assertIsNone(boards.lookup(HOME), address)

    def test_own_bbs_is_called_at_its_local_address(self):
        boards = plugin(ROOT / 'web/boards.csv', HOME + '=192.168.212.200:6400')
        with mock.patch('socket.gethostbyname', side_effect=AssertionError('no lookup needed')):
            self.assertEqual(boards.lookup(HOME), ['192.168.212.200', '6400'])
        self.assertIsNone(boards.lookup('192.168.212.200:6400'))


if __name__ == '__main__':
    unittest.main()
