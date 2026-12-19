#!/usr/bin/env python3
"""Community share server for maps and outfits.

Standard library only (Python 3.9+), with one SQLite file for storage. Run it on the VPS
behind nginx or Caddy for HTTPS; the web build needs HTTPS when the game page is HTTPS.

    python3 share_server.py --port 8787 --db share.db
    ADMIN_TOKEN=<long random string> python3 share_server.py ...

API (JSON; CORS is open so the web build can call it):
    GET  /api/health
  accounts (username + password; "(auth)" = header "Authorization: Bearer <token>"):
    POST /api/auth/register  {name, password}  -> {token, user: {id, name}}
    POST /api/auth/login     {name, password}  -> {token, user}
    POST /api/auth/logout    (auth)            ends this session
    GET  /api/me             (auth)            {user, friends_pending}; also marks you online
    POST /api/me/password    (auth) {old, new} ends your other sessions
    POST /api/me/sync        (auth) {device, xp, medals: {track: 1-3}, school: [id], look_rev?, look?, force?}
                             -> {xp, xp_here, map_xp, medals, school, look_rev, look?}. xp is what was earned on that
                             device (the account's total is the sum over devices); the look comes back only
                             when the account's is newer than look_rev. Private to the account.
    GET  /api/users/<name>                     {user: {name, created, online}, maps: [...]}
                             map_xp: the XP the account's maps have earned from downloads (in xp already).
  map download XP: the first time a signed-in player (not its owner) downloads a map, its owner gets
    MAP_DOWNLOAD_XP (at most MAP_XP_PER_DAY players per map a day), kept in saves.xp under "maps".
  community items (maps posted before accounts have no owner; only admin can change those):
    GET  /api/items?kind=map|outfit|moveset&sort=new|top|downloads&q=text&owner=<name>&offset=0&limit=30
    GET  /api/items/<id>            full item with its data payload (counts a download)
    GET  /api/items/<id>/thumb      PNG thumbnail
    GET  /api/code/<CODE>           same as /api/items/<id>, looked up by share code
    POST /api/items                 (auth) {kind, name, data, thumb?, description?, difficulty?, remix_of?} -> {id, code, version}
    POST /api/items/<id>/update     (auth, owner) {name?, data?, thumb?, description?, difficulty?} -> {id, code, version}
                                    new data bumps the version and clears the map's leaderboard
    POST /api/items/<id>/delete     (auth, owner)
    POST /api/items/<id>/like
    POST /api/items/<id>/report     {reason?}  (hidden automatically after REPORT_HIDE reports)
                                    Pictures in an upload or update (the thumbnail, an outfit's
                                    artwork) go through nsfw_check.py: clear nudity is refused (422),
                                    borderline goes up hidden with one report, for an admin to look at
  friends (auth):
    GET  /api/live                  {rooms: [{key, room, map, map_id, riders: [name]}], riders}
                                    who rides online now (public; from mp_server.py)
    GET  /api/friends               {friends: [{name, online, since, riding: {key, map, room}|null}],
                                     incoming: [name], outgoing: [name]}   (riding: from mp_server.py)
    POST /api/friends/request {name}   (accepts if they already asked you)
    POST /api/friends/accept  {name}
    POST /api/friends/remove  {name}   unfriend, decline or cancel
  time trials on community maps (one best time per account per track; track = map-<item id>, or
  map-<item id>-t-<trail id> for one of the map's saved trails):
    GET  /api/times?track=<id>&limit=20      {times: [{id, rank, name, ms, splits, created}], total, version}
    GET  /api/times/<id>/ghost               the run's ghost (binary, see GHOST_MAGIC)
    POST /api/times  (auth) {track, version, ms, splits, ghost}  -> {id, rank, total, best, improved}
  anonymous play stats (the game's Settings > Online > Share anonymous stats; no accounts, no IPs kept):
    POST /api/stats  {install, session, v, os, secs, t: {activity: s}, maps: {name: s}, n: {count},
                      flags: {name: bool|number}}   one row per session, updated in place each minute.
                      tools/stats_report.py summarises them (over SSH, read-only).
  admin (header X-Admin-Token, or signed in as an account with users.admin = 1, set on the server:
         sqlite3 share.db "UPDATE users SET admin = 1 WHERE id = <id>"; GET /api/me says admin: true):
    GET  /api/admin/reported
    POST /api/admin/items/<id>/hide | /unhide | /delete
    POST /api/admin/times/<id>/delete
"""

import argparse
import base64
import binascii
import hashlib
import json
import os
import re
import secrets
import sqlite3
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

import nsfw_check

MAX_BODY = 6 * 1024 * 1024          # one upload, base64 included
MAX_DATA = 4 * 1024 * 1024          # decoded payload
MAX_THUMB = 256 * 1024
KINDS = ("map", "outfit", "moveset")
REPORT_HIDE = 3
UPLOADS_PER_HOUR = 20
ACTIONS_PER_MINUTE = 60
CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"   # no 0/O, 1/I
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"
MAX_GHOST = 2 * 1024 * 1024
GHOST_MAGIC = b"MTBG"               # header: magic, u8 version, u8 hz, u32 frames, u32 ms (little endian)
MIN_RUN_MS = 3000
MAX_RUN_MS = 30 * 60 * 1000
TIMES_PER_HOUR = 60
NAME_RE = re.compile(r"[A-Za-z0-9_\-]{3,20}")
MIN_PASSWORD = 8
SESSION_DAYS = 90
ONLINE_SECS = 150                  # seen this recently = online
MAX_FRIENDS = 500
STATS_MAX = 8 * 1024               # one stats report
STATS_ID = re.compile(r"[0-9a-f]{16,40}")

MAX_LOOK = 5 * 1024 * 1024         # a saved Garage look, JSON with its drawings
MAX_DEVICE_XP = 5_000_000
MAX_DEVICES = 100                  # per account; past it the oldest are added together
MAP_DOWNLOAD_XP = 50               # to a map's owner, once per signed-in player who downloads it
MAP_XP_PER_DAY = 20                # most players a day a map pays for (no farming with new accounts)
DEVICE_ID = re.compile(r"[0-9a-f]{16,40}")
PROGRESS_ID = re.compile(r"[A-Za-z0-9_.:\-]{1,64}")

ADMIN_TOKEN = os.environ.get("ADMIN_TOKEN", "")
_db_lock = threading.Lock()
_db: sqlite3.Connection
_rate: dict = {}
TRUST_PROXY = False
ALLOW_ANON_UPLOADS = False          # --allow-anonymous-uploads: for game builds from before accounts


def init_db(path: str) -> None:
    global _db
    _db = sqlite3.connect(path, check_same_thread=False)
    _db.row_factory = sqlite3.Row
    _db.executescript("""
        PRAGMA journal_mode=WAL;
        CREATE TABLE IF NOT EXISTS items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            code TEXT UNIQUE NOT NULL,
            kind TEXT NOT NULL,
            name TEXT NOT NULL,
            author TEXT NOT NULL,
            data BLOB NOT NULL,
            thumb BLOB,
            created REAL NOT NULL,
            downloads INTEGER NOT NULL DEFAULT 0,
            likes INTEGER NOT NULL DEFAULT 0,
            reports INTEGER NOT NULL DEFAULT 0,
            hidden INTEGER NOT NULL DEFAULT 0,
            ip TEXT
        );
        CREATE INDEX IF NOT EXISTS items_kind ON items(kind, hidden, created);
        CREATE TABLE IF NOT EXISTS votes (
            item INTEGER NOT NULL, ip TEXT NOT NULL, what TEXT NOT NULL,
            PRIMARY KEY (item, ip, what)
        );
        CREATE TABLE IF NOT EXISTS times (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            track TEXT NOT NULL,
            name TEXT NOT NULL,
            ms INTEGER NOT NULL,
            splits TEXT NOT NULL DEFAULT '[]',
            ghost BLOB NOT NULL,
            created REAL NOT NULL,
            ip TEXT,
            UNIQUE (track, name)
        );
        CREATE INDEX IF NOT EXISTS times_track ON times(track, ms);
        CREATE TABLE IF NOT EXISTS users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT UNIQUE NOT NULL COLLATE NOCASE,
            pw TEXT NOT NULL,              -- scrypt$<salt hex>$<hash hex>
            created REAL NOT NULL,
            last_seen REAL NOT NULL DEFAULT 0,
            ip TEXT
        );
        CREATE TABLE IF NOT EXISTS sessions (
            token_hash TEXT PRIMARY KEY,   -- sha256 of the bearer token; the token itself is never stored
            user INTEGER NOT NULL,
            created REAL NOT NULL,
            last_used REAL NOT NULL
        );
        CREATE INDEX IF NOT EXISTS sessions_user ON sessions(user);
        CREATE TABLE IF NOT EXISTS friends (
            a INTEGER NOT NULL,            -- asked
            b INTEGER NOT NULL,            -- was asked
            accepted INTEGER NOT NULL DEFAULT 0,
            created REAL NOT NULL,
            PRIMARY KEY (a, b)
        );
        CREATE INDEX IF NOT EXISTS friends_b ON friends(b);
        CREATE TABLE IF NOT EXISTS map_downloads (
            item INTEGER NOT NULL, user INTEGER NOT NULL, created REAL NOT NULL,
            PRIMARY KEY (item, user)
        );
        CREATE TABLE IF NOT EXISTS saves (
            user INTEGER PRIMARY KEY,
            xp TEXT NOT NULL DEFAULT '{}',     -- {device: [xp earned there, last change]}
            medals TEXT NOT NULL DEFAULT '{}', -- {track: 1 bronze, 2 silver, 3 gold}
            school TEXT NOT NULL DEFAULT '[]',
            look TEXT,                         -- the game's Garage look (GarageLook.pack), as sent
            look_rev INTEGER NOT NULL DEFAULT 0,
            updated REAL NOT NULL
        );
        CREATE TABLE IF NOT EXISTS stats (
            session TEXT PRIMARY KEY,      -- random per game launch
            install TEXT NOT NULL,         -- random per install (user://stats.cfg); not tied to an account
            day TEXT NOT NULL,             -- UTC date the session started
            started REAL NOT NULL,
            updated REAL NOT NULL,
            version TEXT NOT NULL,
            os TEXT NOT NULL,
            secs REAL NOT NULL,
            data TEXT NOT NULL             -- the rest of the report, JSON
        );
        CREATE INDEX IF NOT EXISTS stats_install ON stats(install);
        CREATE INDEX IF NOT EXISTS stats_day ON stats(day);
    """)
    # columns added after the first release
    for table, col, decl in (("items", "owner", "INTEGER"), ("items", "version", "INTEGER NOT NULL DEFAULT 1"),
                             ("items", "updated", "REAL"), ("times", "user", "INTEGER"),
                             ("users", "riding", "TEXT"),    # riding: set by mp_server.py while connected
                             ("users", "admin", "INTEGER NOT NULL DEFAULT 0"),  # moderator: may delete / hide anything
                             # maps (2026-12-19): a description, a difficulty (-1 none, 0 green .. 3 double black)
                             # and the map it was remixed from (its id, name and maker, kept if it's deleted)
                             ("items", "description", "TEXT NOT NULL DEFAULT ''"),
                             ("items", "difficulty", "INTEGER NOT NULL DEFAULT -1"),
                             ("items", "remix_of", "INTEGER"), ("items", "remix_name", "TEXT"),
                             ("items", "remix_author", "TEXT")):
        have = [r["name"] for r in _db.execute("PRAGMA table_info(%s)" % table)]
        if col not in have:
            _db.execute("ALTER TABLE %s ADD COLUMN %s %s" % (table, col, decl))
    _db.execute("CREATE INDEX IF NOT EXISTS items_owner ON items(owner)")
    _db.commit()


# ------------------------------------------------------------------ accounts

def hash_password(pw: str) -> str:
    salt = secrets.token_bytes(16)
    h = hashlib.scrypt(pw.encode(), salt=salt, n=2 ** 14, r=8, p=1, dklen=32)
    return "scrypt$%s$%s" % (salt.hex(), h.hex())


def check_password(pw: str, stored: str) -> bool:
    try:
        kind, salt, want = stored.split("$")
        if kind != "scrypt":
            return False
        h = hashlib.scrypt(pw.encode(), salt=bytes.fromhex(salt), n=2 ** 14, r=8, p=1, dklen=32)
    except (ValueError, TypeError):
        return False
    return secrets.compare_digest(h.hex(), want)


def pay_map_download(item: int, owner: int, user: int) -> bool:
    """A signed-in player downloaded someone's map: the first time, its owner gets MAP_DOWNLOAD_XP
    (into saves.xp["maps"], which the account's total adds up). Call holding _db_lock."""
    now = time.time()
    if _db.execute("INSERT OR IGNORE INTO map_downloads (item, user, created) VALUES (?,?,?)",
                   (item, user, now)).rowcount != 1:
        return False                   # this player has had it before
    today = _db.execute("SELECT COUNT(*) FROM map_downloads WHERE item = ? AND created > ?",
                        (item, now - 86400)).fetchone()[0]
    if today > MAP_XP_PER_DAY:
        return False
    _db.execute("INSERT OR IGNORE INTO saves (user, updated) VALUES (?,?)", (owner, now))
    per = json.loads(_db.execute("SELECT xp FROM saves WHERE user = ?", (owner,)).fetchone()["xp"])
    per["maps"] = [min(per.get("maps", [0])[0] + MAP_DOWNLOAD_XP, MAX_DEVICE_XP), now]
    _db.execute("UPDATE saves SET xp = ?, updated = ? WHERE user = ?", (json.dumps(per), now, owner))
    return True


def token_hash(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def new_session(user_id: int) -> str:
    token = secrets.token_urlsafe(32)
    now = time.time()
    _db.execute("INSERT INTO sessions (token_hash, user, created, last_used) VALUES (?,?,?,?)",
                (token_hash(token), user_id, now, now))
    return token


def public_user(row) -> dict:
    return {"id": row["id"], "name": row["name"]}


def is_online(row) -> bool:
    return time.time() - (row["last_seen"] or 0) < ONLINE_SECS


def clean_text(s, limit: int, fallback: str) -> str:
    s = re.sub(r"[\x00-\x1f\x7f]", "", str(s or "")).strip()
    return s[:limit] if s else fallback


def new_code() -> str:
    return "".join(secrets.choice(CODE_ALPHABET) for _ in range(6))


def allow(ip: str, bucket: str, limit: int, window: float) -> bool:
    now = time.time()
    key = (ip, bucket)
    hits = [t for t in _rate.get(key, []) if now - t < window]
    if len(hits) >= limit:
        _rate[key] = hits
        return False
    hits.append(now)
    _rate[key] = hits
    if len(_rate) > 50000:
        _rate.clear()
    return True


NUDE_REFUSED = "That picture isn't allowed here (it looks like nudity). Change it and try again."


def item_pictures(kind: str, data: bytes, thumb) -> list:
    """The pictures an upload shows other players: its thumbnail and an outfit's artwork layers."""
    out = [thumb] if thumb else []
    if kind == "outfit" and data:
        try:
            tex = json.loads(data.decode("utf-8")).get("textures", {})
            for v in (tex.values() if isinstance(tex, dict) else []):
                if isinstance(v, str) and len(v) <= 4 * MAX_DATA // 3 + 4:
                    out.append(base64.b64decode(v))
        except (ValueError, AttributeError, binascii.Error, UnicodeDecodeError):
            pass
    return out


def summary(row: sqlite3.Row) -> dict:
    return {"id": row["id"], "code": row["code"], "kind": row["kind"], "name": row["name"],
            "author": row["author"], "created": row["created"], "downloads": row["downloads"],
            "likes": row["likes"], "size": len(row["data"]), "has_thumb": row["thumb"] is not None,
            "owned": row["owner"] is not None, "owner": row["owner"], "version": row["version"],
            "updated": row["updated"], "description": row["description"] or "",
            "difficulty": row["difficulty"] if row["difficulty"] is not None else -1,
            "remix_of": row["remix_of"], "remix_name": row["remix_name"], "remix_author": row["remix_author"]}


def map_meta(body: dict, old=None) -> tuple:
    """Description and difficulty from an upload / update body (an update keeps what it leaves out)."""
    desc = clean_text(body.get("description"), 300, "") if "description" in body else (old["description"] if old else "")
    try:
        diff = int(body.get("difficulty", old["difficulty"] if old else -1))
    except (TypeError, ValueError):
        diff = -1
    return desc, max(-1, min(3, diff))


def check_ghost(ghost: bytes, ms: int) -> str:
    """Header sanity: the ghost has to be about as long as the time it claims."""
    if len(ghost) < 14 or not ghost.startswith(GHOST_MAGIC):
        return "bad ghost"
    hz = ghost[5]
    frames = int.from_bytes(ghost[6:10], "little")
    ghost_ms = int.from_bytes(ghost[10:14], "little")
    if hz < 5 or hz > 60 or frames < 2 or ghost_ms != ms:
        return "bad ghost"
    if abs((frames - 1) * 1000.0 / hz - ms) > 1000.0:
        return "ghost does not match the time"
    return ""


def track_item(track: str):
    """The map item a track id names (None when unknown or hidden). Call under _db_lock."""
    # a map's own race track, or one of its saved trails: map-<id>-t-<trail id>
    m = re.fullmatch(r"map-(\d{1,9})(?:-t-[a-z0-9]{1,12})?", track)
    if not m:
        return None
    return _db.execute("SELECT id, version FROM items WHERE id = ? AND kind = 'map' AND hidden = 0",
                       (int(m.group(1)),)).fetchone()


def board(track: str, limit: int) -> list:
    rows = _db.execute("SELECT id, name, ms, splits, created FROM times WHERE track = ? "
                       "ORDER BY ms, created LIMIT ?", (track, limit)).fetchall()
    return [{"id": r["id"], "rank": i + 1, "name": r["name"], "ms": r["ms"],
             "splits": json.loads(r["splits"]), "created": r["created"]} for i, r in enumerate(rows)]


class Handler(BaseHTTPRequestHandler):
    server_version = "MTBShare/1"

    # ------------------------------------------------------------- plumbing
    def log_message(self, fmt, *args):
        print("%s %s" % (self.client_ip(), fmt % args), flush=True)

    def client_ip(self) -> str:
        if TRUST_PROXY:
            cf = self.headers.get("CF-Connecting-IP", "")    # behind the Cloudflare proxy
            if cf:
                return cf.strip()
            fwd = self.headers.get("X-Forwarded-For", "")
            if fwd:
                return fwd.split(",")[-1].strip()
        return self.client_address[0]

    def cors(self):
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Methods", "GET, POST, OPTIONS")
        self.send_header("Access-Control-Allow-Headers", "Content-Type, X-Admin-Token, Authorization")

    def reply(self, code: int, obj) -> None:
        body = json.dumps(obj).encode()
        self.send_response(code)
        self.cors()
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def error(self, code: int, msg: str) -> None:
        self.reply(code, {"error": msg})

    def body_json(self):
        n = int(self.headers.get("Content-Length") or 0)
        if n > MAX_BODY:
            return None, "too large"
        try:
            return (json.loads(self.rfile.read(n) or b"{}"), None)
        except (ValueError, UnicodeDecodeError):
            return None, "bad json"

    def user(self):
        """The signed-in account (sqlite Row) from the bearer token, or None. Marks it online."""
        auth = self.headers.get("Authorization", "")
        if not auth.startswith("Bearer "):
            return None
        th = token_hash(auth[7:].strip())
        now = time.time()
        with _db_lock:
            row = _db.execute("SELECT u.*, s.last_used FROM sessions s JOIN users u ON u.id = s.user "
                              "WHERE s.token_hash = ?", (th,)).fetchone()
            if row is None:
                return None
            if now - row["last_used"] > SESSION_DAYS * 86400:
                _db.execute("DELETE FROM sessions WHERE token_hash = ?", (th,))
                _db.commit()
                return None
            if now - row["last_used"] > 30:
                _db.execute("UPDATE sessions SET last_used = ? WHERE token_hash = ?", (now, th))
                _db.execute("UPDATE users SET last_seen = ? WHERE id = ?", (now, row["id"]))
                _db.commit()
        return row

    def need_user(self):
        u = self.user()
        if u is None:
            self.error(401, "sign in first")
        return u

    def is_admin(self) -> bool:
        """The admin token, or a signed-in moderator account (users.admin = 1)."""
        tok = self.headers.get("X-Admin-Token", "")
        if ADMIN_TOKEN and tok and secrets.compare_digest(tok, ADMIN_TOKEN):
            return True
        u = self.user()
        return u is not None and bool(u["admin"])

    def do_OPTIONS(self):
        self.send_response(204)
        self.cors()
        self.end_headers()

    # ------------------------------------------------------------- GET
    def do_GET(self):
        url = urlparse(self.path)
        parts = [p for p in url.path.split("/") if p]
        q = parse_qs(url.query)
        if parts == ["api", "health"]:
            return self.reply(200, {"ok": True, "nsfw_check": nsfw_check.available()})
        if parts == ["api", "items"]:
            return self.list_items(q)
        if len(parts) == 3 and parts[:2] == ["api", "items"] and parts[2].isdigit():
            return self.get_item("id", int(parts[2]))
        if len(parts) == 4 and parts[:2] == ["api", "items"] and parts[3] == "thumb" and parts[2].isdigit():
            return self.get_thumb(int(parts[2]))
        if len(parts) == 3 and parts[:2] == ["api", "code"]:
            return self.get_item("code", parts[2].upper())
        if parts == ["api", "times"]:
            return self.list_times(q)
        if parts == ["api", "me"]:
            return self.me()
        if parts == ["api", "friends"]:
            return self.list_friends()
        if parts == ["api", "live"]:
            return self.list_live()
        if len(parts) == 3 and parts[:2] == ["api", "users"]:
            return self.profile(parts[2])
        if len(parts) == 4 and parts[:2] == ["api", "times"] and parts[2].isdigit() and parts[3] == "ghost":
            return self.get_ghost(int(parts[2]))
        if parts == ["api", "admin", "reported"]:
            if not self.is_admin():
                return self.error(403, "admin only")
            with _db_lock:
                rows = _db.execute("SELECT * FROM items WHERE reports > 0 ORDER BY reports DESC LIMIT 200").fetchall()
            return self.reply(200, {"items": [dict(summary(r), reports=r["reports"], hidden=r["hidden"]) for r in rows]})
        self.error(404, "not found")

    def list_items(self, q):
        kind = q.get("kind", ["map"])[0]
        if kind not in KINDS:
            return self.error(400, "bad kind")
        order = {"new": "created DESC", "top": "likes DESC, created DESC",
                 "downloads": "downloads DESC, created DESC"}.get(q.get("sort", ["new"])[0], "created DESC")
        try:
            offset = max(0, int(q.get("offset", ["0"])[0]))
            limit = min(60, max(1, int(q.get("limit", ["30"])[0])))
        except ValueError:
            return self.error(400, "bad paging")
        text = q.get("q", [""])[0][:60]
        sql = "SELECT * FROM items WHERE kind = ? AND hidden = 0"
        args = [kind]
        owner = q.get("owner", [""])[0][:20]
        if owner:
            sql += " AND owner = (SELECT id FROM users WHERE name = ?)"
            args.append(owner)
        if text:
            sql += " AND (name LIKE ? OR author LIKE ? OR code = ?)"
            like = "%" + text.replace("%", "").replace("_", "") + "%"
            args += [like, like, text.upper()]
        sql += " ORDER BY " + order + " LIMIT ? OFFSET ?"
        args += [limit + 1, offset]
        with _db_lock:
            rows = _db.execute(sql, args).fetchall()
        self.reply(200, {"items": [summary(r) for r in rows[:limit]], "more": len(rows) > limit})

    def get_item(self, field: str, value):
        u = self.user()
        with _db_lock:
            row = _db.execute("SELECT * FROM items WHERE %s = ? AND hidden = 0" % field, (value,)).fetchone()
            if row is None:
                return self.error(404, "not found")
            _db.execute("UPDATE items SET downloads = downloads + 1 WHERE id = ?", (row["id"],))
            if u is not None and row["kind"] == "map" and row["owner"] is not None and row["owner"] != u["id"]:
                pay_map_download(row["id"], row["owner"], u["id"])
            _db.commit()
        out = summary(row)
        out["data"] = base64.b64encode(row["data"]).decode()
        self.reply(200, out)

    def list_times(self, q):
        track = q.get("track", [""])[0][:40]
        try:
            limit = min(100, max(1, int(q.get("limit", ["20"])[0])))
        except ValueError:
            return self.error(400, "bad limit")
        with _db_lock:
            times = board(track, limit)
            total = _db.execute("SELECT COUNT(*) FROM times WHERE track = ?", (track,)).fetchone()[0]
            item = track_item(track)
        self.reply(200, {"track": track, "times": times, "total": total,
                         "version": item["version"] if item else 0})

    def get_ghost(self, time_id: int):
        with _db_lock:
            row = _db.execute("SELECT ghost FROM times WHERE id = ?", (time_id,)).fetchone()
        if row is None:
            return self.error(404, "not found")
        self.send_response(200)
        self.cors()
        self.send_header("Content-Type", "application/octet-stream")
        self.send_header("Content-Length", str(len(row["ghost"])))
        self.end_headers()
        self.wfile.write(row["ghost"])

    def get_thumb(self, item_id: int):
        with _db_lock:
            row = _db.execute("SELECT thumb FROM items WHERE id = ? AND hidden = 0", (item_id,)).fetchone()
        if row is None or row["thumb"] is None:
            return self.error(404, "no thumbnail")
        self.send_response(200)
        self.cors()
        self.send_header("Content-Type", "image/png")
        self.send_header("Cache-Control", "public, max-age=86400")
        self.send_header("Content-Length", str(len(row["thumb"])))
        self.end_headers()
        self.wfile.write(row["thumb"])

    # ------------------------------------------------------------- POST
    def do_POST(self):
        parts = [p for p in urlparse(self.path).path.split("/") if p]
        ip = self.client_ip()
        if parts == ["api", "items"]:
            return self.upload(ip)
        if len(parts) == 4 and parts[:2] == ["api", "items"] and parts[2].isdigit() and parts[3] in ("like", "report"):
            return self.vote(ip, int(parts[2]), parts[3])
        if len(parts) == 4 and parts[:2] == ["api", "items"] and parts[2].isdigit() and parts[3] in ("update", "delete"):
            return self.change_item(ip, int(parts[2]), parts[3])
        if len(parts) == 3 and parts[:2] == ["api", "auth"] and parts[2] in ("register", "login", "logout"):
            return getattr(self, "auth_" + parts[2])(ip)
        if parts == ["api", "me", "password"]:
            return self.change_password(ip)
        if parts == ["api", "me", "sync"]:
            return self.sync(ip)
        if len(parts) == 3 and parts[:2] == ["api", "friends"] and parts[2] in ("request", "accept", "remove"):
            return self.friend(ip, parts[2])
        if len(parts) == 5 and parts[:3] == ["api", "admin", "items"] and parts[3].isdigit():
            return self.admin(int(parts[3]), parts[4])
        if parts == ["api", "times"]:
            return self.post_time(ip)
        if parts == ["api", "stats"]:
            return self.post_stats(ip)
        if parts[:3] == ["api", "admin", "times"] and len(parts) == 5 and parts[3].isdigit() and parts[4] == "delete":
            if not self.is_admin():
                return self.error(403, "admin only")
            with _db_lock:
                _db.execute("DELETE FROM times WHERE id = ?", (int(parts[3]),))
                _db.commit()
            return self.reply(200, {"ok": True})
        self.error(404, "not found")

    def post_stats(self, ip: str):
        """One session's anonymous play stats (see the API notes). The IP is only used for the
        in-memory rate limit, never stored."""
        if not allow(ip, "stats", 20, 60.0):
            return self.error(429, "slow down")
        n = int(self.headers.get("Content-Length") or 0)
        if n > STATS_MAX:
            return self.error(413, "too large")
        body, err = self.body_json()
        if err or not isinstance(body, dict):
            return self.error(400, err or "bad json")
        install, session = str(body.get("install", "")), str(body.get("session", ""))
        if not (STATS_ID.fullmatch(install) and STATS_ID.fullmatch(session)):
            return self.error(400, "bad id")
        try:
            secs = max(0.0, min(float(body.get("secs", 0)), 86400.0))
        except (TypeError, ValueError):
            return self.error(400, "bad secs")
        rest = {}
        for key in ("t", "maps", "n", "flags"):
            part = body.get(key, {})
            if not isinstance(part, dict) or len(part) > 40:
                continue
            clean = {}
            for k, v in part.items():
                if isinstance(v, bool) or (isinstance(v, (int, float)) and abs(v) < 1e7):
                    clean[clean_text(k, 32, "?")] = v
            rest[key] = clean
        now = time.time()
        day = time.strftime("%Y-%m-%d", time.gmtime(now))
        version = clean_text(body.get("v", ""), 24, "?")
        os_name = clean_text(body.get("os", ""), 16, "?")
        with _db_lock:
            _db.execute("INSERT INTO stats (session, install, day, started, updated, version, os, secs, data) "
                        "VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT(session) DO UPDATE SET "
                        "updated = excluded.updated, secs = excluded.secs, data = excluded.data "
                        "WHERE stats.install = excluded.install",
                        (session, install, day, now, now, version, os_name, secs, json.dumps(rest)))
            _db.commit()
        return self.reply(200, {"ok": True})

    def upload(self, ip: str):
        u = self.user()
        if u is None and not ALLOW_ANON_UPLOADS:
            return self.error(401, "sign in first")
        if not allow(ip, "upload", UPLOADS_PER_HOUR, 3600) or (u is not None and not allow(str(u["id"]), "upload", UPLOADS_PER_HOUR, 3600)):
            return self.error(429, "too many uploads, try again later")
        body, err = self.body_json()
        if err:
            return self.error(413 if err == "too large" else 400, err)
        kind = body.get("kind")
        if kind not in KINDS:
            return self.error(400, "bad kind")
        try:
            data = base64.b64decode(body.get("data", ""), validate=True)
            thumb = base64.b64decode(body["thumb"], validate=True) if body.get("thumb") else None
        except (binascii.Error, ValueError, TypeError):
            return self.error(400, "bad base64")
        if not data or len(data) > MAX_DATA:
            return self.error(413, "data missing or too large")
        if thumb is not None and (len(thumb) > MAX_THUMB or not thumb.startswith(PNG_MAGIC)):
            thumb = None
        name = clean_text(body.get("name"), 40, "Untitled")
        desc, diff = map_meta(body)
        remix = (None, None, None)
        try:
            parent_id = int(body.get("remix_of") or 0)
        except (TypeError, ValueError):
            parent_id = 0
        if parent_id > 0 and kind == "map":
            with _db_lock:
                parent = _db.execute("SELECT id, name, author FROM items WHERE id = ? AND kind = 'map'", (parent_id,)).fetchone()
            if parent is not None:
                remix = (parent["id"], parent["name"], parent["author"])
        check = nsfw_check.verdict(item_pictures(kind, data, thumb))
        if check == "block":
            return self.error(422, NUDE_REFUSED)
        held = 1 if check == "review" else 0      # hidden, with one report: in the admin list
        with _db_lock:
            for _ in range(10):
                code = new_code()
                try:
                    cur = _db.execute(
                        "INSERT INTO items (code, kind, name, author, data, thumb, created, ip, owner, version, "
                        "hidden, reports, description, difficulty, remix_of, remix_name, remix_author) "
                        "VALUES (?,?,?,?,?,?,?,?,?,1,?,?,?,?,?,?,?)",
                        (code, kind, name, u["name"] if u else clean_text(body.get("author"), 24, "anonymous"),
                         data, thumb, time.time(), ip, u["id"] if u else None, held, held, desc, diff) + remix)
                    _db.commit()
                    return self.reply(201, {"id": cur.lastrowid, "code": code, "version": 1})
                except sqlite3.IntegrityError:
                    continue
        self.error(500, "could not allocate a code")

    def post_time(self, ip: str):
        u = self.need_user()
        if u is None:
            return
        if not allow(ip, "time", TIMES_PER_HOUR, 3600):
            return self.error(429, "too many runs posted, try again later")
        body, err = self.body_json()
        if err:
            return self.error(413 if err == "too large" else 400, err)
        track = str(body.get("track", ""))[:40]
        with _db_lock:
            item = track_item(track)
        if item is None:
            return self.error(400, "unknown track")
        try:
            version = int(body.get("version", 1))
        except (ValueError, TypeError):
            version = 0
        if version != item["version"]:
            return self.error(409, "this map was updated by its maker: download it again to race the new version")
        try:
            ms = int(body.get("ms"))
            splits = [int(x) for x in body.get("splits", [])][:32]
            ghost = base64.b64decode(body.get("ghost", ""), validate=True)
        except (binascii.Error, ValueError, TypeError):
            return self.error(400, "bad run")
        if ms < MIN_RUN_MS or ms > MAX_RUN_MS or any(x <= 0 or x >= ms for x in splits):
            return self.error(400, "bad time")
        if len(ghost) > MAX_GHOST:
            return self.error(413, "ghost too large")
        problem = check_ghost(ghost, ms)
        if problem:
            return self.error(400, problem)
        name = u["name"]
        with _db_lock:
            row = _db.execute("SELECT id, ms FROM times WHERE track = ? AND (user = ? OR (user IS NULL AND name = ?))",
                              (track, u["id"], name)).fetchone()
            improved = row is None or ms < row["ms"]
            if row is None:
                _db.execute("INSERT INTO times (track, name, ms, splits, ghost, created, ip, user) VALUES (?,?,?,?,?,?,?,?)",
                            (track, name, ms, json.dumps(splits), ghost, time.time(), ip, u["id"]))
            elif improved:
                _db.execute("UPDATE times SET ms = ?, splits = ?, ghost = ?, created = ?, ip = ?, user = ?, name = ? "
                            "WHERE id = ?", (ms, json.dumps(splits), ghost, time.time(), ip, u["id"], name, row["id"]))
            _db.commit()
            mine = _db.execute("SELECT id, ms, created FROM times WHERE track = ? AND user = ?", (track, u["id"])).fetchone()
            rank = 1 + _db.execute("SELECT COUNT(*) FROM times WHERE track = ? AND (ms < ? OR (ms = ? AND created < ?))",
                                   (track, mine["ms"], mine["ms"], mine["created"])).fetchone()[0]
            total = _db.execute("SELECT COUNT(*) FROM times WHERE track = ?", (track,)).fetchone()[0]
        self.reply(200, {"id": mine["id"], "rank": rank, "total": total, "best": mine["ms"], "improved": improved})

    # ------------------------------------------------------------- accounts
    def _credentials(self):
        body, err = self.body_json()
        if err:
            self.error(400, err)
            return None, None
        return str(body.get("name", "")).strip(), str(body.get("password", ""))

    def auth_register(self, ip: str):
        if not allow(ip, "register", 5, 3600):
            return self.error(429, "too many new accounts from here, try again later")
        name, pw = self._credentials()
        if name is None:
            return
        if not NAME_RE.fullmatch(name):
            return self.error(400, "names are 3-20 letters, numbers, _ or -")
        if len(pw) < MIN_PASSWORD or len(pw) > 200:
            return self.error(400, "passwords need at least %d characters" % MIN_PASSWORD)
        h = hash_password(pw)
        with _db_lock:
            try:
                cur = _db.execute("INSERT INTO users (name, pw, created, last_seen, ip) VALUES (?,?,?,?,?)",
                                  (name, h, time.time(), time.time(), ip))
            except sqlite3.IntegrityError:
                return self.error(409, "that name is taken")
            token = new_session(cur.lastrowid)
            _db.commit()
        self.reply(201, {"token": token, "user": {"id": cur.lastrowid, "name": name}})

    def auth_login(self, ip: str):
        name, pw = self._credentials()
        if name is None:
            return
        if not allow(ip, "login", 20, 600) or not allow(name.lower(), "login", 10, 600):
            return self.error(429, "too many tries, wait a few minutes")
        with _db_lock:
            row = _db.execute("SELECT * FROM users WHERE name = ?", (name,)).fetchone()
        if row is None or not check_password(pw, row["pw"]):
            return self.error(401, "wrong name or password")
        with _db_lock:
            token = new_session(row["id"])
            _db.execute("UPDATE users SET last_seen = ? WHERE id = ?", (time.time(), row["id"]))
            _db.commit()
        self.reply(200, {"token": token, "user": public_user(row)})

    def auth_logout(self, ip: str):
        auth = self.headers.get("Authorization", "")
        if auth.startswith("Bearer "):
            with _db_lock:
                _db.execute("DELETE FROM sessions WHERE token_hash = ?", (token_hash(auth[7:].strip()),))
                _db.commit()
        self.reply(200, {"ok": True})

    def me(self):
        u = self.need_user()
        if u is None:
            return
        with _db_lock:
            pending = _db.execute("SELECT COUNT(*) FROM friends WHERE b = ? AND accepted = 0", (u["id"],)).fetchone()[0]
        self.reply(200, {"user": public_user(u), "friends_pending": pending, "admin": bool(u["admin"])})

    def change_password(self, ip: str):
        u = self.need_user()
        if u is None:
            return
        body, err = self.body_json()
        if err:
            return self.error(400, err)
        if not allow(str(u["id"]), "password", 10, 3600):
            return self.error(429, "too many tries, try again later")
        new = str(body.get("new", ""))
        if not check_password(str(body.get("old", "")), u["pw"]):
            return self.error(401, "current password is wrong")
        if len(new) < MIN_PASSWORD or len(new) > 200:
            return self.error(400, "passwords need at least %d characters" % MIN_PASSWORD)
        th = token_hash(self.headers.get("Authorization", "")[7:].strip())
        with _db_lock:
            _db.execute("UPDATE users SET pw = ? WHERE id = ?", (hash_password(new), u["id"]))
            _db.execute("DELETE FROM sessions WHERE user = ? AND token_hash != ?", (u["id"], th))
            _db.commit()
        self.reply(200, {"ok": True})

    def sync(self, ip: str):
        """The account's copy of the player's level, medals and Garage look (see the API notes)."""
        u = self.need_user()
        if u is None:
            return
        if not allow(str(u["id"]), "sync", 30, 60):
            return self.error(429, "too many saves, try again in a minute")
        body, err = self.body_json()
        if err or not isinstance(body, dict):
            return self.error(400, err or "bad json")
        device, xp = body.get("device"), body.get("xp")
        medals, school = body.get("medals", {}), body.get("school", [])
        rev, look = body.get("look_rev"), body.get("look")

        def whole(v):
            return isinstance(v, (int, float)) and not isinstance(v, bool) and 0 <= v < 1e12 and v == int(v)
        if not isinstance(device, str) or not DEVICE_ID.fullmatch(device) or not whole(xp) \
                or not isinstance(medals, dict) or not isinstance(school, list) \
                or (rev is not None and not whole(rev)) or (look is not None and (rev is None or not isinstance(look, dict))):
            return self.error(400, "bad save")
        xp = min(int(xp), MAX_DEVICE_XP)
        packed = json.dumps(look, separators=(",", ":")) if look is not None else None
        if packed is not None and len(packed) > MAX_LOOK:
            return self.error(413, "that outfit is too large to save")
        now = time.time()
        with _db_lock:
            _db.execute("INSERT OR IGNORE INTO saves (user, updated) VALUES (?,?)", (u["id"], now))
            row = _db.execute("SELECT xp, medals, school, look_rev FROM saves WHERE user = ?", (u["id"],)).fetchone()
            per, have, done = json.loads(row["xp"]), json.loads(row["medals"]), json.loads(row["school"])
            if xp > per.get(device, [0])[0]:
                per[device] = [xp, now]
            while len(per) > MAX_DEVICES:
                old = sorted((k for k in per if k not in (device, "older", "maps")), key=lambda k: per[k][1])[0]
                per["older"] = [per.get("older", [0])[0] + per.pop(old)[0], now]
            for k, v in list(medals.items())[:5000]:
                if PROGRESS_ID.fullmatch(k) and whole(v) and 1 <= v <= 3 and (k in have or len(have) < 5000):
                    have[k] = max(int(v), have.get(k, 0))
            for k in school[:200]:
                if isinstance(k, str) and PROGRESS_ID.fullmatch(k) and k not in done and len(done) < 200:
                    done.append(k)
            cur = row["look_rev"]
            out = {}
            if packed is not None and (cur == 0 or body.get("force") is True or cur == int(rev)):
                cur = max(cur, int(rev)) + 1
                _db.execute("UPDATE saves SET look = ?, look_rev = ? WHERE user = ?", (packed, cur, u["id"]))
            elif rev is not None and cur > int(rev):
                out["look"] = json.loads(_db.execute("SELECT look FROM saves WHERE user = ?", (u["id"],)).fetchone()["look"])
            _db.execute("UPDATE saves SET xp = ?, medals = ?, school = ?, updated = ? WHERE user = ?",
                        (json.dumps(per), json.dumps(have), json.dumps(done), now, u["id"]))
            _db.commit()
        out.update(xp=sum(v[0] for v in per.values()), xp_here=per.get(device, [0])[0], map_xp=per.get("maps", [0])[0],
                   medals=have, school=done, look_rev=cur)
        self.reply(200, out)

    def profile(self, name: str):
        with _db_lock:
            row = _db.execute("SELECT * FROM users WHERE name = ?", (name[:20],)).fetchone()
            if row is None:
                return self.error(404, "no such rider")
            maps = _db.execute("SELECT * FROM items WHERE owner = ? AND hidden = 0 ORDER BY created DESC LIMIT 60",
                               (row["id"],)).fetchall()
        self.reply(200, {"user": {"name": row["name"], "created": row["created"], "online": is_online(row)},
                         "maps": [summary(r) for r in maps]})

    # ------------------------------------------------------------- owned items
    def change_item(self, ip: str, item_id: int, action: str):
        u = self.user()
        admin = self.is_admin()
        if u is None and not admin:
            return self.error(401, "sign in first")
        with _db_lock:
            row = _db.execute("SELECT * FROM items WHERE id = ?", (item_id,)).fetchone()
        if row is None:
            return self.error(404, "not found")
        if not admin and row["owner"] != u["id"]:
            return self.error(403, "only its maker can change this")
        if action == "delete":
            with _db_lock:
                _db.execute("DELETE FROM items WHERE id = ?", (item_id,))
                _db.execute("DELETE FROM times WHERE track = ? OR track LIKE ?", ("map-%d" % item_id, "map-%d-t-%%" % item_id))
                _db.execute("DELETE FROM votes WHERE item = ?", (item_id,))
                _db.commit()
            return self.reply(200, {"ok": True})
        if not allow(ip, "upload", UPLOADS_PER_HOUR, 3600):
            return self.error(429, "too many uploads, try again later")
        body, err = self.body_json()
        if err:
            return self.error(413 if err == "too large" else 400, err)
        name = clean_text(body.get("name"), 40, row["name"]) if "name" in body else row["name"]
        desc, diff = map_meta(body, row)
        data = row["data"]
        thumb = row["thumb"]
        version = row["version"]
        try:
            if body.get("data"):
                data = base64.b64decode(body["data"], validate=True)
                if len(data) > MAX_DATA:
                    return self.error(413, "data too large")
                version += 1
            if body.get("thumb"):
                t = base64.b64decode(body["thumb"], validate=True)
                if len(t) <= MAX_THUMB and t.startswith(PNG_MAGIC):
                    thumb = t
        except (binascii.Error, ValueError, TypeError):
            return self.error(400, "bad base64")
        held = 0
        if data is not row["data"] or thumb is not row["thumb"]:
            check = nsfw_check.verdict(item_pictures(row["kind"], data, thumb))
            if check == "block":
                return self.error(422, NUDE_REFUSED)
            held = 1 if check == "review" and not admin else 0
        with _db_lock:
            _db.execute("UPDATE items SET name = ?, data = ?, thumb = ?, version = ?, updated = ?, "
                        "hidden = MAX(hidden, ?), reports = reports + ?, description = ?, difficulty = ? WHERE id = ?",
                        (name, data, thumb, version, time.time(), held, held, desc, diff, item_id))
            if version != row["version"]:
                # a different map now: old times and ghosts no longer fit it
                _db.execute("DELETE FROM times WHERE track = ? OR track LIKE ?", ("map-%d" % item_id, "map-%d-t-%%" % item_id))
            _db.commit()
        self.reply(200, {"id": item_id, "code": row["code"], "version": version})

    # ------------------------------------------------------------- friends
    def list_friends(self):
        u = self.need_user()
        if u is None:
            return
        with _db_lock:
            rows = _db.execute(
                "SELECT f.a, f.b, f.accepted, f.created, u.name, u.last_seen, u.riding FROM friends f "
                "JOIN users u ON u.id = CASE WHEN f.a = ? THEN f.b ELSE f.a END "
                "WHERE f.a = ? OR f.b = ? ORDER BY u.name COLLATE NOCASE", (u["id"], u["id"], u["id"])).fetchall()
        out = {"friends": [], "incoming": [], "outgoing": []}
        for r in rows:
            if r["accepted"]:
                riding = None
                if r["riding"]:
                    try:
                        riding = json.loads(r["riding"])      # {key, map, room} from the relay
                    except ValueError:
                        riding = None
                out["friends"].append({"name": r["name"], "online": is_online(r) or riding is not None,
                                       "since": r["created"], "riding": riding})
            elif r["b"] == u["id"]:
                out["incoming"].append(r["name"])
            else:
                out["outgoing"].append(r["name"])
        self.reply(200, out)

    def list_live(self):
        """Who is riding online right now (users.riding, kept by mp_server.py), by map and room."""
        with _db_lock:
            rows = _db.execute("SELECT name, riding FROM users WHERE riding IS NOT NULL "
                               "ORDER BY name COLLATE NOCASE").fetchall()
        rooms = {}
        for r in rows:
            try:
                where = json.loads(r["riding"])
            except ValueError:
                continue
            k = (str(where.get("key", "")), int(where.get("room", 0)))
            room = rooms.setdefault(k, {"key": k[0], "room": k[1], "map": str(where.get("map", "")),
                                        "map_id": int(where.get("map_id", 0) or 0), "riders": []})
            room["riders"].append(r["name"])
        live = sorted(rooms.values(), key=lambda x: (-len(x["riders"]), x["map"].lower()))[:50]
        self.reply(200, {"rooms": live, "riders": len(rows)})

    def friend(self, ip: str, action: str):
        u = self.need_user()
        if u is None:
            return
        if not allow(str(u["id"]), "friend", ACTIONS_PER_MINUTE, 60):
            return self.error(429, "slow down")
        body, err = self.body_json()
        if err:
            return self.error(400, err)
        with _db_lock:
            other = _db.execute("SELECT id, name FROM users WHERE name = ?", (str(body.get("name", ""))[:20],)).fetchone()
            if other is None:
                return self.error(404, "no rider with that name")
            if other["id"] == u["id"]:
                return self.error(400, "that's you")
            me, them = u["id"], other["id"]
            mine = _db.execute("SELECT * FROM friends WHERE a = ? AND b = ?", (me, them)).fetchone()
            theirs = _db.execute("SELECT * FROM friends WHERE a = ? AND b = ?", (them, me)).fetchone()
            if action == "remove":
                _db.execute("DELETE FROM friends WHERE (a = ? AND b = ?) OR (a = ? AND b = ?)", (me, them, them, me))
                _db.commit()
                return self.reply(200, {"ok": True, "status": "none"})
            if theirs is not None:          # they asked first: request or accept both make you friends
                _db.execute("UPDATE friends SET accepted = 1 WHERE a = ? AND b = ?", (them, me))
                _db.commit()
                return self.reply(200, {"ok": True, "status": "friends", "name": other["name"]})
            if action == "accept":
                return self.error(404, "%s hasn't asked to be friends" % other["name"])
            if mine is not None:
                return self.reply(200, {"ok": True, "status": "friends" if mine["accepted"] else "requested",
                                        "name": other["name"]})
            count = _db.execute("SELECT COUNT(*) FROM friends WHERE a = ? OR b = ?", (me, me)).fetchone()[0]
            if count >= MAX_FRIENDS:
                return self.error(400, "friend list is full")
            _db.execute("INSERT INTO friends (a, b, accepted, created) VALUES (?,?,0,?)", (me, them, time.time()))
            _db.commit()
        self.reply(200, {"ok": True, "status": "requested", "name": other["name"]})

    def vote(self, ip: str, item_id: int, what: str):
        if not allow(ip, "vote", ACTIONS_PER_MINUTE, 60):
            return self.error(429, "slow down")
        with _db_lock:
            row = _db.execute("SELECT id FROM items WHERE id = ?", (item_id,)).fetchone()
            if row is None:
                return self.error(404, "not found")
            try:
                _db.execute("INSERT INTO votes (item, ip, what) VALUES (?,?,?)", (item_id, ip, what))
            except sqlite3.IntegrityError:
                return self.reply(200, {"ok": True, "already": True})
            if what == "like":
                _db.execute("UPDATE items SET likes = likes + 1 WHERE id = ?", (item_id,))
            else:
                _db.execute("UPDATE items SET reports = reports + 1, hidden = CASE WHEN reports + 1 >= ? "
                            "THEN 1 ELSE hidden END WHERE id = ?", (REPORT_HIDE, item_id))
            _db.commit()
        self.reply(200, {"ok": True})

    def admin(self, item_id: int, action: str):
        if not self.is_admin():
            return self.error(403, "admin only")
        sql = {"hide": "UPDATE items SET hidden = 1 WHERE id = ?",
               "unhide": "UPDATE items SET hidden = 0, reports = 0 WHERE id = ?",
               "delete": "DELETE FROM items WHERE id = ?"}.get(action)
        if sql is None:
            return self.error(404, "unknown action")
        with _db_lock:
            _db.execute(sql, (item_id,))
            if action == "delete":
                _db.execute("DELETE FROM times WHERE track = ? OR track LIKE ?", ("map-%d" % item_id, "map-%d-t-%%" % item_id))
            _db.commit()
        self.reply(200, {"ok": True})


def main():
    global TRUST_PROXY, ALLOW_ANON_UPLOADS
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="127.0.0.1", help="bind address (keep 127.0.0.1 behind a proxy)")
    ap.add_argument("--port", type=int, default=8787)
    ap.add_argument("--db", default="share.db")
    ap.add_argument("--allow-anonymous-uploads", action="store_true",
                    help="accept unowned uploads without an account (game builds from before accounts)")
    ap.add_argument("--behind-proxy", action="store_true",
                    help="trust X-Forwarded-For from the reverse proxy for rate limits")
    a = ap.parse_args()
    TRUST_PROXY = a.behind_proxy
    ALLOW_ANON_UPLOADS = a.allow_anonymous_uploads
    init_db(a.db)
    threading.Thread(target=nsfw_check.available, daemon=True).start()     # load the model now
    if not ADMIN_TOKEN:
        print("note: ADMIN_TOKEN is not set, so the admin endpoints are disabled", flush=True)
    srv = ThreadingHTTPServer((a.host, a.port), Handler)
    print("share server on http://%s:%d  (db %s)" % (a.host, a.port, a.db), flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
