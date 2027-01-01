"""Token plugin for websockify: the web page can only call the BBSes in boards.csv.

LOCAL_BOARDS says where to find a BBS of this network, as
public.name:port=192.168.1.2:port. Separate several with spaces.
"""
import csv
import ipaddress
import os
import socket

from websockify.token_plugins import BasePlugin

LOCAL = dict(pair.split('=') for pair in os.environ.get('LOCAL_BOARDS', '').split())


class Boards(BasePlugin):
    def lookup(self, token):
        with open(self.source, encoding='utf-8', newline='') as file:
            if token not in [row['address'] for row in csv.DictReader(file)]:
                return None
        # websockify runs this in the process of the call, before it dials
        socket.setdefaulttimeout(15)
        if token in LOCAL:
            return LOCAL[token].rsplit(':', 1)
        host, port = token.rsplit(':', 1)
        # Whoever owns a name in the list could make it point into this network
        address = socket.gethostbyname(host)
        return [address, port] if ipaddress.ip_address(address).is_global else None
