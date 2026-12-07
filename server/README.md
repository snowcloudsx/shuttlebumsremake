# Community share server

One file, Python standard library only: `share_server.py`, storing items in SQLite. The game's
"Community maps & outfits" panel (pause menu) talks to it.

## Deploy on the VPS (Debian / Ubuntu)

1. In Cloudflare DNS add an `A` record, for example `share.<your-domain>` → the VPS IP.
   Leave it **DNS only** (grey cloud) the first time so Caddy can get its certificate; you
   can turn the orange proxy on afterwards (SSL mode "Full (strict)").
2. On the VPS, as root:

   ```sh
   apt update && apt install -y python3 caddy
   useradd --system --home /opt/mtbshare --shell /usr/sbin/nologin mtbshare
   mkdir -p /opt/mtbshare && cp share_server.py /opt/mtbshare/
   chown -R mtbshare: /opt/mtbshare
   cp mtbshare.service /etc/systemd/system/
   # put a long random admin token in the unit (Environment=ADMIN_TOKEN=...)
   systemctl daemon-reload && systemctl enable --now mtbshare
   cp Caddyfile /etc/caddy/Caddyfile   # edit the domain first
   systemctl reload caddy
   ufw allow 22,80,443/tcp && ufw enable   # if ufw is used
   ```

3. Check it: `curl https://share.<your-domain>/api/health` → `{"ok": true}`.
4. In the game: pause → Community maps & outfits → Server: `https://share.<your-domain>`.
   To make that the default for everyone, set `application/config/share_server` in
   project.godot.

The server listens on 127.0.0.1:8787 only; Caddy terminates HTTPS in front of it (the web
build can only call an HTTPS API).

## Moderation

Anyone can report an item; 3 reports hide it automatically. With the admin token:

```sh
T=<admin token>; S=https://share.<your-domain>
curl -H "X-Admin-Token: $T" $S/api/admin/reported
curl -X POST -H "X-Admin-Token: $T" $S/api/admin/items/<id>/hide     # or unhide / delete
```

Thumbnails can be viewed at `$S/api/items/<id>/thumb`.

## Backups

The whole community is the single file `/opt/mtbshare/share.db` (plus `-wal`). Copy it with
`sqlite3 share.db ".backup backup.db"` while running.
