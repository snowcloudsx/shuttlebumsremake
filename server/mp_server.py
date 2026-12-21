#!/usr/bin/env python3
"""Multiplayer relay for MTB Sim: riders on the same map see each other.

Standard library only (Python 3.8+): asyncio plus a minimal WebSocket (RFC 6455) server.
It does no physics. Each game simulates its own bike and sends its pose about 15 times a
second; the relay forwards each pose to the other riders in the same room, prefixed with the
sender's slot number. Accounts come from the share server's database (same session tokens).

    python3 mp_server.py --port 8791 --db share.db

Behind Caddy: `handle /mp { reverse_proxy 127.0.0.1:8790 }` (Caddy passes WebSocket upgrades).
It writes users.riding / last_seen in the share server's database (same file; SQLite WAL).

Protocol (one WebSocket per rider):
  client -> server, text JSON:
    {"t":"hello","token","map","map_name","look"?,"join"?}   first message: sign in + pick room
    {"t":"chat","text"}                                       <= 120 chars, 1 per second
    {"t":"look","look"}                                       outfit / paint changed
    {"t":"art","layer","h","d"}    outfit artwork (shirt/pants/helmet/beanie), base64 WebP <= 62000 chars;
                                   the look names each layer by hash ("art_<layer>": h or "")
    {"t":"rut","c":[[kx,kz,b64],...]}  ruts this rider dug (riding rooms only, <= RUT_BATCH chunks):
                                   b64 = base64 gzip of 32x32 cell bytes + a 32x32 mask
                                   (1 = set, 2 = set if the deeper rut, 0 = leave)
  client -> server, binary: one pose packet (<= 1500 bytes, <= 25 a second)
  server -> client, text JSON:
    {"t":"welcome","you","room","map_name","players":[{"slot","name","look"}]}
    {"t":"join","slot","name","look"} / {"t":"leave","slot"} / {"t":"look","slot","look"}
    {"t":"chat","slot","name","text"} / {"t":"error","error"}
    {"t":"art","slot","layer","h","d"}   relayed live, and stored ones sent to a newcomer, once
                                         nsfw_check.py passes it (nudity: dropped, and the sender
                                         gets a chat line from "Server")
    {"t":"rut","c":[[kx,kz,b64],...]}    ruts: b64 = base64 gzip of the chunk's 32x32 cell bytes as
                                         the server has them. Every stored chunk of the map goes
                                         to a rider as they join; changes go to all riders of the map
  server -> client, binary: u8 sender slot + the sender's pose packet

Ruts are kept per map key in memory (not on disk): every rider on a map digs the same ground,
and the ruts stay until the server restarts (RUT_KEYS maps, RUT_CHUNKS chunks a map).

Trains (riding rooms only): a party inside a room that starts runs together. The leader picks
the start; the riders spawn there one after another (leader first, then join order, "gap"
seconds apart). A rider who crashes or stops is "down" and spectates; the next run starts when
everyone is down and the leader resets.
  client -> server: {"t":"train","op":...}
    create | leave | disband | accept | decline
    invite {"name"} | kick {"name"}            leader only; invites go to riders in this room
    settings {"gap"}                            leader only, 0.5 .. 5 s
    go {"xf":[12 numbers],"v":[3 numbers]}      leader only, when no run is going (or all are down)
    down                                        this rider crashed / stopped / finished
    stop                                        leader only: ends the run for everyone
    weather {"wx":{key: number | bool}}         leader only: the leader's sky and ground, sent
                                                every few seconds; only TRAIN_WX keys are kept
  server -> client:
    {"t":"train","id","leader","members":[slots],"gap","run","running","down":[slots]}  (id 0: not in one)
    {"t":"train_invite","id","name"}   {"t":"train_go","run","order":[slots],"gap","xf","v"}
    {"t":"train_note","text"}          why something didn't happen / what changed
    {"t":"train_weather","wx"}         the leader's weather, to the other members (and to a
                                       rider as they join); trains only, never the whole room

Build sessions (Workshop co-editing): map key "build-<CODE>" (6 letters / digits). "host": true
opens the session (the code must be free), anyone else needs an open session with that code.
The first rider is the host; when the host leaves the next lowest slot takes over. In a build
room these are relayed too (each with the sender's "slot" added):
    {"t":"cells","i","v"}  {"t":"data","set","del"}   terrain cells / editor data (to all others)
    {"t":"cur","p","r"}                                 editor cursor (to all others, <= 25 a second)
    {"t":"snap_req"}                                    asks the host for the whole map
    {"t":"snap","to","id","i","n","d"}                  one part of it (to slot "to" only)
  server -> client: {"t":"host","slot"} when the host changes; "welcome" carries "host".
Build connections don't count as riding: they don't kick your ride connection or set presence.

Rooms are per map key ("map-<id>@v<version>" for a shared map, else "sig-<fingerprint>"), at most ROOM_SIZE riders;
when one is full the next rider opens another. "join": "<rider name>" asks for that rider's
room (same map, if there is space). Presence: users.riding holds where you ride (JSON) while
connected, for the friends list.
"""

import argparse
import asyncio
import base64
import gzip
import hashlib
import json
import re
import sqlite3
import struct
import zlib
import time

import nsfw_check

GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
ROOM_SIZE = 8
MAX_FRAME = 64 * 1024
MAX_POSE = 1500
POSE_RATE = 25            # packets a second per rider (token bucket)
CHAT_LEN = 120
SESSION_DAYS = 90
IDLE_SECS = 25.0          # nothing heard (not even a pong) for this long: drop
PING_SECS = 8.0
MAX_LOOK = 4096           # bytes of look JSON
ART_LAYERS = ("shirt", "pants", "helmet", "beanie")
MAX_ART = 62000           # base64 chars of one artwork layer (WebP)
ART_RATE = (6, 20.0)      # at most 6 artwork messages per 20 s per rider
TRAIN_GAP = (0.5, 5.0)
ART_HASH_RE = re.compile(r"[0-9a-f]{1,32}")
MAP_KEY_RE = re.compile(r"(map-\d{1,9}@v\d{1,6}|sig-[0-9a-f]{16}|build-[A-Z0-9]{6})")
BUILD_RELAY = ("cells", "data", "snap")
RUT_CELLS = 32 * 32
RUT_BATCH = 32            # chunks a message
RUT_RATE = (12.0, 8.0)    # token bucket: burst, messages a second
RUT_CHUNKS = 20000        # chunks kept per map (1 KB each)
RUT_KEYS = 40             # maps kept; the one ridden longest ago goes first
RUT_RANGE = 1 << 20       # |chunk coordinate| bound

_db: sqlite3.Connection
_rooms: dict = {}         # map key -> list of Room
_by_user: dict = {}       # user id -> Client
_ruts: dict = {}          # map key -> {"chunks": {(kx, kz): bytearray}, "used": monotonic time}
_next_train = 1
_next_room = 1


class Room:
    def __init__(self, key: str, map_name: str):
        global _next_room
        self.key = key
        self.map_name = map_name
        self.id = _next_room
        _next_room += 1
        self.players: dict = {}           # slot -> Client
        self.build = key.startswith("build-")
        self.host = 0
        m = re.match(r"map-(\d+)@", key)
        self.map_id = int(m.group(1)) if m else 0     # friends without the map download it to join
        self.trains: dict = {}            # id -> Train

    def free_slot(self) -> int:
        for s in range(1, ROOM_SIZE + 1):
            if s not in self.players:
                return s
        return 0


class Train:
    def __init__(self, leader):
        global _next_train
        self.id = _next_train
        _next_train += 1
        self.members = [leader]           # Clients, in start order; members[0] leads
        self.gap = 1.0
        self.run = 0
        self.running = False
        self.down: set = set()            # slots done with this run
        self.weather: dict = {}           # the leader's last weather (TRAIN_WX keys)

    def state(self) -> dict:
        return {"t": "train", "id": self.id, "leader": self.members[0].slot,
                "members": [m.slot for m in self.members], "gap": self.gap, "run": self.run,
                "running": self.running, "down": sorted(self.down)}

    def tell(self, obj) -> None:
        for m in self.members:
            m.send_json(obj)

    def note(self, text: str) -> None:
        self.tell({"t": "train_note", "text": text})


class Client:
    def __init__(self, reader, writer):
        self.reader = reader
        self.writer = writer
        self.user_id = 0
        self.name = ""
        self.look = {}
        self.art = {}                     # layer -> {"h", "d"}: outfit artwork, for late joiners
        self.art_times = []
        self.art_want = {}                # layer -> hash of the newest artwork sent (being checked)
        self.room = None
        self.slot = 0
        self.heard = time.monotonic()
        self.last_chat = 0.0
        self.tokens = float(POSE_RATE)
        self.refill = time.monotonic()
        self.closed = False
        self.train = None
        self.invite = 0                   # train id this rider was last invited to
        self.rut_tokens = RUT_RATE[0]
        self.rut_refill = time.monotonic()

    # ---------------------------------------------------------------- sending
    def send_frame(self, opcode: int, payload: bytes, droppable=False) -> None:
        if self.closed:
            return
        # a slow connection: poses are lossy, skip them rather than queue
        if droppable and self.writer.transport.get_write_buffer_size() > 256 * 1024:
            return
        n = len(payload)
        if n < 126:
            head = struct.pack("!BB", 0x80 | opcode, n)
        elif n < 65536:
            head = struct.pack("!BBH", 0x80 | opcode, 126, n)
        else:
            head = struct.pack("!BBQ", 0x80 | opcode, 127, n)
        try:
            self.writer.write(head + payload)
        except (ConnectionError, RuntimeError):
            self.closed = True

    def send_json(self, obj) -> None:
        self.send_frame(0x1, json.dumps(obj, separators=(",", ":")).encode())

    def close(self) -> None:
        if not self.closed:
            self.send_frame(0x8, b"")
            self.closed = True
        try:
            self.writer.close()
        except Exception:
            pass


# -------------------------------------------------------------------- database

def init_db(path: str) -> None:
    global _db
    _db = sqlite3.connect(path, check_same_thread=False, timeout=5.0)
    _db.row_factory = sqlite3.Row
    _db.execute("PRAGMA journal_mode=WAL")
    have = [r["name"] for r in _db.execute("PRAGMA table_info(users)")]
    if have and "riding" not in have:
        _db.execute("ALTER TABLE users ADD COLUMN riding TEXT")
    if have:
        _db.execute("UPDATE users SET riding = NULL WHERE riding IS NOT NULL")   # nobody is connected yet
    _db.commit()


def user_for_token(token: str):
    th = hashlib.sha256(token.encode()).hexdigest()
    row = _db.execute("SELECT u.id, u.name, s.last_used FROM sessions s JOIN users u ON u.id = s.user "
                      "WHERE s.token_hash = ?", (th,)).fetchone()
    if row is None or time.time() - row["last_used"] > SESSION_DAYS * 86400:
        return None
    return row


def set_riding(user_id: int, room) -> None:
    value = None if room is None else json.dumps({"key": room.key, "map": room.map_name, "room": room.id,
                                                  "map_id": room.map_id})
    try:
        _db.execute("UPDATE users SET riding = ?, last_seen = ? WHERE id = ?", (value, time.time(), user_id))
        _db.commit()
    except sqlite3.Error:
        pass


# -------------------------------------------------------------------- rooms

def place_build(client: Client, key: str, map_name: str, host: bool):
    """A build session: one room per code. (None, reason) if it can't be joined."""
    rooms = _rooms.get(key, [])
    if host and rooms:
        return None, "that session code is taken, try again"
    if not host and not rooms:
        return None, "no open session with that code"
    if rooms:
        room = rooms[0]
        if not room.free_slot():
            return None, "that session is full"
    else:
        room = Room(key, map_name)
        _rooms[key] = [room]
    client.room = room
    client.slot = room.free_slot()
    room.players[client.slot] = client
    if not room.host:
        room.host = client.slot
    return room, ""


def place(client: Client, key: str, map_name: str, join: str) -> Room:
    rooms = _rooms.setdefault(key, [])
    room = None
    if join:
        for other in _by_user.values():
            if other.name.lower() == join.lower() and other.room and other.room.key == key \
                    and other.room.free_slot():
                room = other.room
                break
    if room is None:
        for r in rooms:
            if r.free_slot():
                room = r
                break
    if room is None:
        room = Room(key, map_name)
        rooms.append(room)
    client.room = room
    client.slot = room.free_slot()
    room.players[client.slot] = client
    return room


def leave(client: Client) -> None:
    room = client.room
    if room is None:
        return
    train_leave(client, "left")
    room.players.pop(client.slot, None)
    for other in room.players.values():
        other.send_json({"t": "leave", "slot": client.slot})
    if room.build and room.host == client.slot and room.players:
        room.host = min(room.players)
        for other in room.players.values():
            other.send_json({"t": "host", "slot": room.host})
    if not room.players:
        rooms = _rooms.get(room.key, [])
        if room in rooms:
            rooms.remove(room)
        if not rooms:
            _rooms.pop(room.key, None)
    client.room = None
    if _by_user.get(client.user_id) is client:
        del _by_user[client.user_id]
        set_riding(client.user_id, None)


def clean_look(look) -> dict:
    if not isinstance(look, dict):
        return {}
    raw = json.dumps(look)
    if len(raw) > MAX_LOOK:
        return {}
    return {str(k)[:24]: v for k, v in look.items() if isinstance(v, (str, int, float, bool))}


# -------------------------------------------------------------------- websocket

async def handshake(reader, writer) -> bool:
    try:
        raw = await asyncio.wait_for(reader.readuntil(b"\r\n\r\n"), 10.0)
    except (asyncio.TimeoutError, asyncio.IncompleteReadError, asyncio.LimitOverrunError, ConnectionError):
        return False
    lines = raw.decode("latin-1").split("\r\n")
    parts = lines[0].split(" ")
    if len(parts) < 2 or parts[0] != "GET" or not parts[1].split("?")[0].endswith("/mp"):
        writer.write(b"HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\n\r\n")
        return False
    headers = {}
    for line in lines[1:]:
        if ":" in line:
            k, v = line.split(":", 1)
            headers[k.strip().lower()] = v.strip()
    key = headers.get("sec-websocket-key", "")
    if "websocket" not in headers.get("upgrade", "").lower() or not key:
        writer.write(b"HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n")
        return False
    accept = base64.b64encode(hashlib.sha1((key + GUID).encode()).digest()).decode()
    writer.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
                  "Sec-WebSocket-Accept: %s\r\n\r\n" % accept).encode())
    await writer.drain()
    return True


async def read_frame(reader):
    """(opcode, payload) of one client frame; raises on protocol errors or EOF."""
    b0, b1 = await reader.readexactly(2)
    opcode = b0 & 0x0F
    if not b0 & 0x80 or opcode == 0x0:
        raise ValueError("fragmented frames are not supported")
    if not b1 & 0x80:
        raise ValueError("client frames must be masked")
    n = b1 & 0x7F
    if n == 126:
        n = struct.unpack("!H", await reader.readexactly(2))[0]
    elif n == 127:
        n = struct.unpack("!Q", await reader.readexactly(8))[0]
    if n > MAX_FRAME:
        raise ValueError("frame too large")
    mask = await reader.readexactly(4)
    raw = await reader.readexactly(n)
    if n == 0:
        return opcode, b""
    m = int.from_bytes((mask * (n // 4 + 1))[:n], "big")
    return opcode, (int.from_bytes(raw, "big") ^ m).to_bytes(n, "big")


# -------------------------------------------------------------------- one rider

async def handle(reader, writer):
    if not await handshake(reader, writer):
        writer.close()
        return
    c = Client(reader, writer)
    pinger = asyncio.ensure_future(keepalive(c))
    try:
        await serve(c)
    except (asyncio.IncompleteReadError, ConnectionError, ValueError, asyncio.TimeoutError):
        pass
    finally:
        pinger.cancel()
        leave(c)
        c.close()


async def keepalive(c: Client):
    while not c.closed:
        await asyncio.sleep(PING_SECS)
        if time.monotonic() - c.heard > IDLE_SECS:
            c.close()
            return
        c.send_frame(0x9, b"")
        try:
            await c.writer.drain()
        except ConnectionError:
            return


async def serve(c: Client):
    while not c.closed:
        opcode, data = await asyncio.wait_for(read_frame(c.reader), IDLE_SECS + 5)
        c.heard = time.monotonic()
        if opcode == 0x8:
            return
        if opcode == 0x9:
            c.send_frame(0xA, data)
            continue
        if opcode == 0xA:
            continue
        if opcode == 0x1:
            try:
                msg = json.loads(data.decode())
            except (ValueError, UnicodeDecodeError):
                continue
            if not isinstance(msg, dict):
                continue
            if c.room is None:
                if msg.get("t") != "hello" or not hello(c, msg):
                    return
            else:
                on_text(c, msg)
        elif opcode == 0x2 and c.room is not None:
            on_pose(c, data)
        try:
            await c.writer.drain()
        except ConnectionError:
            return


def hello(c: Client, msg: dict) -> bool:
    user = user_for_token(str(msg.get("token", ""))[:200])
    if user is None:
        c.send_json({"t": "error", "error": "sign in again to ride online"})
        return False
    key = str(msg.get("map", ""))[:40]
    if not MAP_KEY_RE.fullmatch(key):
        c.send_json({"t": "error", "error": "this map can't be ridden online"})
        return False
    map_name = re.sub(r"[\x00-\x1f\x7f]", "", str(msg.get("map_name", "")))[:40] or key
    if key.startswith("build-"):
        # co-editing: separate from riding (no kick of the ride connection, no presence)
        c.user_id = user["id"]
        c.name = user["name"]
        c.look = clean_look(msg.get("look"))
        room, why = place_build(c, key, map_name, bool(msg.get("host")))
        if room is None:
            c.send_json({"t": "error", "error": why})
            return False
        c.send_json({"t": "welcome", "you": c.slot, "room": room.id, "map_name": room.map_name,
                     "host": room.host,
                     "players": [{"slot": s, "name": o.name, "look": o.look}
                                 for s, o in room.players.items() if o is not c]})
        for o in room.players.values():
            if o is not c:
                o.send_json({"t": "join", "slot": c.slot, "name": c.name, "look": c.look})
        return True
    old = _by_user.get(user["id"])
    if old is not None:                     # signed in somewhere else (another tab): that one goes
        old.send_json({"t": "error", "error": "you joined from somewhere else"})
        leave(old)
        old.close()
    c.user_id = user["id"]
    c.name = user["name"]
    c.look = clean_look(msg.get("look"))
    room = place(c, key, map_name, str(msg.get("join", ""))[:20])
    _by_user[c.user_id] = c
    set_riding(c.user_id, room)
    c.send_json({"t": "welcome", "you": c.slot, "room": room.id, "map_name": room.map_name,
                 "players": [{"slot": s, "name": o.name, "look": o.look}
                             for s, o in room.players.items() if o is not c]})
    for s, o in room.players.items():
        if o is not c:
            o.send_json({"t": "join", "slot": c.slot, "name": c.name, "look": c.look})
            for layer, a in o.art.items():       # their outfit artwork, for the newcomer
                c.send_json({"t": "art", "slot": s, "layer": layer, "h": a["h"], "d": a["d"]})
    send_ruts(c, key)
    return True


def on_text(c: Client, msg: dict) -> None:
    t = msg.get("t")
    if t == "chat":
        now = time.monotonic()
        text = re.sub(r"[\x00-\x1f\x7f]", "", str(msg.get("text", ""))).strip()[:CHAT_LEN]
        if not text or now - c.last_chat < 1.0:
            return
        c.last_chat = now
        out = {"t": "chat", "slot": c.slot, "name": c.name, "text": text}
        for o in c.room.players.values():
            o.send_json(out)
    elif t == "look":
        c.look = clean_look(msg.get("look"))
        for o in c.room.players.values():
            if o is not c:
                o.send_json({"t": "look", "slot": c.slot, "look": c.look})
    elif t == "train" and not c.room.build:
        on_train(c, msg)
    elif t == "art" and not c.room.build:
        on_art(c, msg)
    elif t == "rut" and not c.room.build:
        on_rut(c, msg)
    elif c.room.build:
        on_build(c, t, msg)


# -------------------------------------------------------------------- trains

def _rider(room: Room, name) -> "Client | None":
    name = str(name or "").strip().lower()
    for o in room.players.values():
        if o.name.lower() == name:
            return o
    return None


def _check_run(tr: Train) -> None:
    """A run ends when every member is down: tell them (the leader can reset now)."""
    if tr.running and all(m.slot in tr.down for m in tr.members):
        tr.running = False
        tr.tell(tr.state())
        tr.note("Everyone's down: %s can start the next run" % tr.members[0].name)


def train_leave(c: Client, why: str) -> None:
    tr = c.train
    if tr is None:
        return
    c.train = None
    was_leader = tr.members[0] is c
    tr.members.remove(c)
    tr.down.discard(c.slot)
    c.send_json({"t": "train", "id": 0})
    if not tr.members:
        c.room.trains.pop(tr.id, None)
        return
    tr.note("%s %s the train" % (c.name, why) +
            ("; %s leads now" % tr.members[0].name if was_leader else ""))
    tr.tell(tr.state())
    _check_run(tr)


def on_train(c: Client, msg: dict) -> None:
    op = msg.get("op")
    room = c.room
    tr = c.train
    leader = tr is not None and tr.members[0] is c

    def no(text):
        c.send_json({"t": "train_note", "text": text})

    if op == "create":
        if tr is not None:
            return no("You're already in a train (/train leave first)")
        tr = Train(c)
        room.trains[tr.id] = tr
        c.train = tr
        c.send_json(tr.state())
    elif op == "invite":
        if tr is None:
            return no("Make a train first: /train create")
        if not leader:
            return no("Only the leader can invite")
        o = _rider(room, msg.get("name"))
        if o is None or o is c:
            return no("No rider called %s here" % str(msg.get("name", ""))[:20])
        if o.train is tr:
            return no("%s is already in your train" % o.name)
        if len(tr.members) >= ROOM_SIZE:
            return no("The train is full")
        o.invite = tr.id
        o.send_json({"t": "train_invite", "id": tr.id, "name": c.name})
        no("Invited %s" % o.name)
    elif op in ("accept", "decline"):
        inv = room.trains.get(c.invite)
        c.invite = 0
        if inv is None:
            return no("No invite to answer")
        if op == "decline":
            inv.members[0].send_json({"t": "train_note", "text": "%s said no to the train" % c.name})
            return
        if len(inv.members) >= ROOM_SIZE:
            return no("That train is full")
        train_leave(c, "left")
        inv.members.append(c)
        c.train = inv
        if inv.running:
            inv.down.add(c.slot)          # joins in for the next run; spectates this one
        inv.note("%s joined the train" % c.name)
        inv.tell(inv.state())
        if inv.weather:
            c.send_json({"t": "train_weather", "wx": inv.weather})
    elif tr is None:
        return no("You're not in a train")
    elif op == "leave":
        train_leave(c, "left")
    elif op == "disband":
        if not leader:
            return no("Only the leader can disband the train")
        for m in list(tr.members):
            m.train = None
            m.send_json({"t": "train", "id": 0})
            m.send_json({"t": "train_note", "text": "%s ended the train" % c.name})
        room.trains.pop(tr.id, None)
    elif op == "kick":
        if not leader:
            return no("Only the leader can kick")
        o = _rider(room, msg.get("name"))
        if o is None or o.train is not tr or o is c:
            return no("%s isn't in your train" % str(msg.get("name", ""))[:20])
        train_leave(o, "was kicked from")
        o.send_json({"t": "train_note", "text": "%s took you off the train" % c.name})
    elif op == "settings":
        if not leader:
            return no("Only the leader can change the settings")
        try:
            gap = float(msg.get("gap"))
        except (TypeError, ValueError):
            return no("Gap is in seconds, e.g. /train settings gap 1.5")
        if gap != gap:
            return
        tr.gap = round(min(max(gap, TRAIN_GAP[0]), TRAIN_GAP[1]), 2)
        tr.note("Gap between riders: %g s" % tr.gap)
        tr.tell(tr.state())
    elif op == "go":
        if not leader:
            return no("Only the leader starts a run")
        if tr.running:
            left = [m.name for m in tr.members if m.slot not in tr.down]
            return no("Still riding: " + ", ".join(left))
        xf, v = msg.get("xf"), msg.get("v")
        if not (isinstance(xf, list) and len(xf) == 12 and isinstance(v, list) and len(v) == 3
                and all(isinstance(x, (int, float)) and abs(x) < 1e6 for x in xf + v)):
            return
        tr.run += 1
        tr.running = True
        tr.down = set()
        tr.tell(tr.state())
        tr.tell({"t": "train_go", "run": tr.run, "order": [m.slot for m in tr.members],
                 "gap": tr.gap, "xf": xf, "v": v})
    elif op == "weather":
        if not leader:
            return
        wx = _clean_weather(msg.get("wx"))
        if not wx:
            return
        tr.weather = wx
        for m in tr.members:
            if m is not c:
                m.send_json({"t": "train_weather", "wx": wx})
    elif op == "down":
        if tr.running and msg.get("run") == tr.run and c.slot not in tr.down:
            tr.down.add(c.slot)
            tr.tell(tr.state())
            _check_run(tr)
    elif op == "stop":
        if not leader:
            return no("Only the leader can stop the run")
        if tr.running:
            tr.running = False
            tr.down = {m.slot for m in tr.members}
            tr.tell(tr.state())
            tr.note("%s stopped the run" % c.name)


# what a leader's weather may carry: sky look, time of day and how far the ground has got
TRAIN_WX = ("w_time", "w_speed", "w_clouds", "w_rain", "w_snow", "w_fog", "w_wind", "w_sky",
            "w_sky_amt", "w_lightning", "w_ground", "g_wet", "g_water", "g_snow")


def _clean_weather(wx) -> dict:
    if not isinstance(wx, dict):
        return {}
    out = {}
    for k in TRAIN_WX:
        v = wx.get(k)
        if isinstance(v, bool):
            out[k] = v
        elif isinstance(v, (int, float)) and abs(v) < 1000:
            out[k] = round(float(v), 4)
    return out


def on_art(c: Client, msg: dict) -> None:
    """Outfit artwork (a painted / uploaded shirt, trousers or helmet as WebP): kept for
    riders who join later and passed to the room. Size and rate limited."""
    layer = msg.get("layer")
    h = msg.get("h")
    d = msg.get("d")
    if layer not in ART_LAYERS or not isinstance(h, str) or not ART_HASH_RE.fullmatch(h) \
            or not isinstance(d, str) or not d or len(d) > MAX_ART:
        return
    now = time.monotonic()
    c.art_times = [x for x in c.art_times if now - x < ART_RATE[1]]
    if len(c.art_times) >= ART_RATE[0]:
        return
    c.art_times.append(now)
    c.art_want[layer] = h
    asyncio.get_running_loop().create_task(_art_checked(c, layer, h, d))


async def _art_checked(c: Client, layer: str, h: str, d: str) -> None:
    """Pass the artwork on once the nudity check (in a worker thread, ~1 s) says it's fine."""
    try:
        pic = base64.b64decode(d, validate=True)
    except (ValueError, TypeError):
        return
    check = await asyncio.get_running_loop().run_in_executor(None, nsfw_check.verdict, [pic])
    if c.closed or c.art_want.get(layer) != h:
        return                  # gone, or the rider changed it again meanwhile
    if check != "ok":
        print("art held (%s): %s %s" % (check, c.name, layer), flush=True)
        c.send_json({"t": "chat", "name": "Server", "text": "Your %s artwork isn't shown to other riders (it looks like nudity)." % layer})
        return
    c.art[layer] = {"h": h, "d": d}
    out = {"t": "art", "slot": c.slot, "layer": layer, "h": h, "d": d}
    for o in c.room.players.values():
        if o is not c:
            o.send_json(out)


# -------------------------------------------------------------------- ruts

def _rut_entry(k, chunk) -> list:
    return [k[0], k[1], base64.b64encode(gzip.compress(bytes(chunk), 6)).decode()]


def send_ruts(c: Client, key: str) -> None:
    """Every rut stored for this map, to a rider who just joined it."""
    store = _ruts.get(key)
    if not store:
        return
    store["used"] = time.monotonic()
    batch = []
    for k, chunk in store["chunks"].items():
        batch.append(_rut_entry(k, chunk))
        if len(batch) >= RUT_BATCH:
            c.send_json({"t": "rut", "c": batch})
            batch = []
    if batch:
        c.send_json({"t": "rut", "c": batch})


def _rut_store(key: str):
    store = _ruts.get(key)
    if store is None:
        if len(_ruts) >= RUT_KEYS:
            oldest = min(_ruts, key=lambda k: _ruts[k]["used"])
            del _ruts[oldest]
        store = _ruts[key] = {"chunks": {}, "used": 0.0}
    store["used"] = time.monotonic()
    return store


def on_rut(c: Client, msg: dict) -> None:
    """Ruts a rider dug: merge them into the map's store, pass the merged chunks to the map's
    other riders (and back to the sender where the store had something it didn't)."""
    now = time.monotonic()
    c.rut_tokens = min(RUT_RATE[0], c.rut_tokens + (now - c.rut_refill) * RUT_RATE[1])
    c.rut_refill = now
    lst = msg.get("c")
    if c.rut_tokens < 1.0 or not isinstance(lst, list) or len(lst) > RUT_BATCH:
        return
    c.rut_tokens -= 1.0
    store = _rut_store(c.room.key)
    chunks = store["chunks"]
    out, back = [], []
    for e in lst:
        if not isinstance(e, list) or len(e) < 3 or not isinstance(e[0], int) \
                or not isinstance(e[1], int) or not isinstance(e[2], str) \
                or abs(e[0]) > RUT_RANGE or abs(e[1]) > RUT_RANGE or len(e[2]) > 8000:
            continue
        try:
            d = zlib_inflate(base64.b64decode(e[2], validate=True), 2 * RUT_CELLS + 1)
        except (ValueError, TypeError, OSError, EOFError):
            continue
        if len(d) != 2 * RUT_CELLS:
            continue
        k = (e[0], e[1])
        chunk = chunks.get(k)
        if chunk is None:
            if len(chunks) >= RUT_CHUNKS:
                continue
            chunk = bytearray(b"\x80" * RUT_CELLS)
        theirs_all = True
        changed = False
        for j in range(RUT_CELLS):
            m = d[RUT_CELLS + j]
            v = d[j]
            if m == 1 or (m == 2 and abs(v - 128) > abs(chunk[j] - 128)):
                if chunk[j] != v:
                    chunk[j] = v
                    changed = True
            elif chunk[j] != v:
                theirs_all = False      # the sender doesn't have what's stored here
        if not changed and theirs_all:
            continue
        chunks[k] = chunk
        entry = _rut_entry(k, chunk)
        if changed:
            out.append(entry)
        if not theirs_all:
            back.append(entry)
    if back:
        c.send_json({"t": "rut", "c": back})
    if out:
        o_msg = {"t": "rut", "c": out}
        for room in _rooms.get(c.room.key, []):
            for o in room.players.values():
                if o is not c:
                    o.send_json(o_msg)


def zlib_inflate(data: bytes, limit: int) -> bytes:
    """gzip data, inflated to at most `limit` bytes (no zip bombs)."""
    z = zlib.decompressobj(16 + zlib.MAX_WBITS)
    return z.decompress(data, limit)


def on_build(c: Client, t, msg: dict) -> None:
    """Workshop co-editing: forward edits to the others in the session (the frame size limit
    bounds each message; edits are never dropped, cursors are rate limited and droppable)."""
    room = c.room
    if t in BUILD_RELAY:
        out = dict(msg)
        out["slot"] = c.slot
        to = out.pop("to", None) if t == "snap" else None
        for s, o in room.players.items():
            if o is not c and (to is None or s == to):
                o.send_json(out)
    elif t == "cur":
        now = time.monotonic()
        c.tokens = min(float(POSE_RATE), c.tokens + (now - c.refill) * POSE_RATE)
        c.refill = now
        if c.tokens < 1.0:
            return
        c.tokens -= 1.0
        out = {"t": "cur", "slot": c.slot, "p": msg.get("p"), "r": msg.get("r")}
        for o in room.players.values():
            if o is not c:
                o.send_frame(0x1, json.dumps(out, separators=(",", ":")).encode(), droppable=True)
    elif t == "snap_req":
        host = room.players.get(room.host)
        if host is not None and host is not c:
            host.send_json({"t": "snap_req", "slot": c.slot})


def on_pose(c: Client, data: bytes) -> None:
    now = time.monotonic()
    c.tokens = min(float(POSE_RATE), c.tokens + (now - c.refill) * POSE_RATE)
    c.refill = now
    if c.tokens < 1.0 or len(data) > MAX_POSE or not data:
        return
    c.tokens -= 1.0
    out = bytes([c.slot]) + data
    for o in c.room.players.values():
        if o is not c:
            o.send_frame(0x2, out, droppable=True)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8790)
    ap.add_argument("--db", default="share.db", help="the share server's database (accounts)")
    a = ap.parse_args()
    init_db(a.db)

    async def run():
        srv = await asyncio.start_server(handle, a.host, a.port, limit=16 * 1024)
        print("multiplayer relay on ws://%s:%d/mp  (db %s)" % (a.host, a.port, a.db), flush=True)
        async with srv:
            await srv.serve_forever()

    asyncio.run(run())


if __name__ == "__main__":
    main()
