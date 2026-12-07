#!/usr/bin/env python3
"""Community share server for maps and outfits.

Standard library only (Python 3.9+), with one SQLite file for storage. Run it on the VPS
behind nginx or Caddy for HTTPS; the web build needs HTTPS when the game page is HTTPS.

    python3 share_server.py --port 8787 --db share.db
    ADMIN_TOKEN=<long random string> python3 share_server.py ...

API (JSON; CORS is open so the web build can call it):
    GET  /api/health
    GET  /api/items?kind=map|outfit&sort=new|top|downloads&q=text&offset=0&limit=30
    GET  /api/items/<id>            full item with its data payload (counts a download)
    GET  /api/items/<id>/thumb      PNG thumbnail
    GET  /api/code/<CODE>           same as /api/items/<id>, looked up by share code
    POST /api/items                 {kind, name, author, data, thumb?} -> {id, code}
    POST /api/items/<id>/like
    POST /api/items/<id>/report     {reason?}  (hidden automatically after REPORT_HIDE reports)
  admin (header X-Admin-Token):
    GET  /api/admin/reported
    POST /api/admin/items/<id>/hide | /unhide | /delete
"""

import argparse
import base64
import binascii
import json
import os
import re
import secrets
import sqlite3
import threading
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

MAX_BODY = 6 * 1024 * 1024          # one upload, base64 included
MAX_DATA = 4 * 1024 * 1024          # decoded payload
MAX_THUMB = 256 * 1024
KINDS = ("map", "outfit")
REPORT_HIDE = 3
UPLOADS_PER_HOUR = 20
ACTIONS_PER_MINUTE = 60
CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"   # no 0/O, 1/I
PNG_MAGIC = b"\x89PNG\r\n\x1a\n"

ADMIN_TOKEN = os.environ.get("ADMIN_TOKEN", "")
_db_lock = threading.Lock()
_db: sqlite3.Connection
_rate: dict = {}
TRUST_PROXY = False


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
    """)
    _db.commit()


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


def summary(row: sqlite3.Row) -> dict:
    return {"id": row["id"], "code": row["code"], "kind": row["kind"], "name": row["name"],
            "author": row["author"], "created": row["created"], "downloads": row["downloads"],
            "likes": row["likes"], "size": len(row["data"]), "has_thumb": row["thumb"] is not None}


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
        self.send_header("Access-Control-Allow-Headers", "Content-Type, X-Admin-Token")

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

    def is_admin(self) -> bool:
        tok = self.headers.get("X-Admin-Token", "")
        return bool(ADMIN_TOKEN) and secrets.compare_digest(tok, ADMIN_TOKEN)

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
            return self.reply(200, {"ok": True})
        if parts == ["api", "items"]:
            return self.list_items(q)
        if len(parts) == 3 and parts[:2] == ["api", "items"] and parts[2].isdigit():
            return self.get_item("id", int(parts[2]))
        if len(parts) == 4 and parts[:2] == ["api", "items"] and parts[3] == "thumb" and parts[2].isdigit():
            return self.get_thumb(int(parts[2]))
        if len(parts) == 3 and parts[:2] == ["api", "code"]:
            return self.get_item("code", parts[2].upper())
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
        with _db_lock:
            row = _db.execute("SELECT * FROM items WHERE %s = ? AND hidden = 0" % field, (value,)).fetchone()
            if row is None:
                return self.error(404, "not found")
            _db.execute("UPDATE items SET downloads = downloads + 1 WHERE id = ?", (row["id"],))
            _db.commit()
        out = summary(row)
        out["data"] = base64.b64encode(row["data"]).decode()
        self.reply(200, out)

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
        if len(parts) == 5 and parts[:3] == ["api", "admin", "items"] and parts[3].isdigit():
            return self.admin(int(parts[3]), parts[4])
        self.error(404, "not found")

    def upload(self, ip: str):
        if not allow(ip, "upload", UPLOADS_PER_HOUR, 3600):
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
        author = clean_text(body.get("author"), 24, "anonymous")
        with _db_lock:
            for _ in range(10):
                code = new_code()
                try:
                    cur = _db.execute(
                        "INSERT INTO items (code, kind, name, author, data, thumb, created, ip) VALUES (?,?,?,?,?,?,?,?)",
                        (code, kind, name, author, data, thumb, time.time(), ip))
                    _db.commit()
                    return self.reply(201, {"id": cur.lastrowid, "code": code})
                except sqlite3.IntegrityError:
                    continue
        self.error(500, "could not allocate a code")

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
            _db.commit()
        self.reply(200, {"ok": True})


def main():
    global TRUST_PROXY
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="127.0.0.1", help="bind address (keep 127.0.0.1 behind a proxy)")
    ap.add_argument("--port", type=int, default=8787)
    ap.add_argument("--db", default="share.db")
    ap.add_argument("--behind-proxy", action="store_true",
                    help="trust X-Forwarded-For from the reverse proxy for rate limits")
    a = ap.parse_args()
    TRUST_PROXY = a.behind_proxy
    init_db(a.db)
    if not ADMIN_TOKEN:
        print("note: ADMIN_TOKEN is not set, so the admin endpoints are disabled", flush=True)
    srv = ThreadingHTTPServer((a.host, a.port), Handler)
    print("share server on http://%s:%d  (db %s)" % (a.host, a.port, a.db), flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
