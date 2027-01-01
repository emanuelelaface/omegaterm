# OmegaTerm in a browser

The desktop interface in [desktop/ui](../desktop/ui) also runs in a browser. A browser cannot open TCP connections, so a small gateway on the web server carries the bytes between the page and the BBS:

```
browser  --https, wss-->  Apache  --ws-->  websockify on 127.0.0.1:16400  --TCP-->  BBS
```

Electron never loads `web.mjs`. The desktop app keeps opening its own connections.

## Install on Debian or Ubuntu with Apache

The commands expect the project in `/var/www/omegaterm`. For another folder, change the paths in `omegaterm-web.service` and in the site.

1. In `omegaterm-web.service` set `LOCAL_BOARDS` to the address of your BBS on your network, as `public.name:port=local.address:port`.
2. Install the gateway and the Apache modules:

   ```sh
   sudo apt install websockify
   sudo cp /var/www/omegaterm/web/omegaterm-web.service /etc/systemd/system/
   sudo systemctl enable --now omegaterm-web
   sudo a2enmod headers proxy proxy_http proxy_wstunnel
   ```

3. In the `<VirtualHost *:443>` of a site with `DocumentRoot /var/www/omegaterm/desktop/ui`, add:

   ```apache
   AddType text/javascript .mjs
   Header set Cache-Control no-cache
   Alias /boards.csv /var/www/omegaterm/web/boards.csv
   ProxyPass /ws ws://127.0.0.1:16400/ retry=0
   ```

4. Run `sudo systemctl restart apache2`.

## Which BBSes can be called

[boards.csv](boards.csv) is the list on the page and also the only list the gateway accepts. To add a BBS, copy its row from [directory/boards.csv](../directory/boards.csv). To offer the whole directory, copy the whole file. Changes apply when the page is loaded again.

The other boards see the address of your web server, whoever is calling. A name in the list that points into a private network is refused, unless it is in `LOCAL_BOARDS`. Do not replace the list with a gateway that calls any address: it would be an open proxy.

## If a call fails

| What you see | Where to look |
|---|---|
| An empty page or list | The browser console. `boards.csv: HTTP 404` means that the `Alias` line is missing |
| The web server could not place the call | `systemctl status omegaterm-web` and `journalctl -u omegaterm-web` |
| No answer | The BBS did not answer within 15 seconds. Check its address in `LOCAL_BOARDS` |

After changing the service file, copy it again and run `sudo systemctl daemon-reload && sudo systemctl restart omegaterm-web`.

## Differences from the desktop app

- There is no direct dial, no editing and no personal page. Only the BBSes in the list can be called.
- Received files go to the browser's downloads.
- The BBS sees all web callers at the address of the web server.
- The connection is encrypted between the browser and the web server. From there to the BBS it is raw TCP.
- A physical keyboard is needed. On a phone the page connects but cannot type.
