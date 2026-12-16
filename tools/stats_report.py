"""Summary of the anonymous play stats (server/share_server.py, table `stats`).

    python tools/stats_report.py [days]             # production, over SSH (needs paramiko)
    python tools/stats_report.py [days] --beta      # the beta server's database
    python tools/stats_report.py [days] --db FILE   # a local share.db (testing)

Answers: how many players, how long they play, what they spend the time on, which maps,
keyboard or controller, and whether they come back. The database is opened read-only. The VPS
host and password come from the gitignored vpsdetails.txt (VPS_DETAILS overrides the path) and
are never printed.
"""
import os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DBS = {"prod": "/opt/mtbshare/share.db", "beta": "/opt/mtbshare-beta/share.db"}

# Runs where the database is (the server, or here with --db): plain Python 3, standard library.
REPORT = r'''
import json, sqlite3, statistics, sys, time
from collections import Counter, defaultdict
db, days = sys.argv[1], int(sys.argv[2])
con = sqlite3.connect("file:%s?mode=ro" % db, uri=True)
con.row_factory = sqlite3.Row
since = time.strftime("%Y-%m-%d", time.gmtime(time.time() - days * 86400))
today = time.strftime("%Y-%m-%d", time.gmtime())
try:
    rows = con.execute("SELECT * FROM stats WHERE day >= ? ORDER BY started", (since,)).fetchall()
    first = {r["install"]: r["d"] for r in con.execute("SELECT install, MIN(day) AS d FROM stats GROUP BY install")}
    seen = defaultdict(set)
    for r in con.execute("SELECT install, day FROM stats"):
        seen[r["install"]].add(r["day"])
except sqlite3.OperationalError:
    print("No stats table yet (the server hasn't had the stats update, or nobody has played since).")
    sys.exit()
def hm(s):
    s = int(s)
    return "%dh %02dm" % (s // 3600, s % 3600 // 60) if s >= 3600 else "%dm %02ds" % (s // 60, s % 60)
def pct(a, b):
    return "%d%%" % round(100.0 * a / b) if b else "-"
def bar(f, w=24):
    return "#" * int(round(f * w))
if not rows:
    print("No sessions in the last %d days." % days)
    sys.exit()
installs = {r["install"] for r in rows}
new = {i for i in installs if first[i] >= since}
secs = [r["secs"] for r in rows]
data = [json.loads(r["data"]) for r in rows]
# a relaunch within RESTART of the last one ending (an update, a browser reload, a crash) is the
# same sitting; launches counted alone made restarts look like players leaving after a minute
RESTART = 10 * 60
sittings = []                     # [install, start, end, secs, launches]
last = {}
for r in rows:
    i = r["install"]
    s0 = last.get(i)
    if s0 is not None and r["started"] - s0[2] <= RESTART:
        s0[2] = max(s0[2], r["updated"])
        s0[3] += r["secs"]
        s0[4] += 1
    else:
        s0 = [i, r["started"], r["updated"], r["secs"], 1]
        sittings.append(s0)
        last[i] = s0
sit = [x[3] for x in sittings]
began = con.execute("SELECT MIN(day) FROM stats").fetchone()[0]
print("LOAM PLAY STATS: last %d days (%s to %s, UTC)" % (days, max(since, began), today))
if began > since:
    print("  (stats only exist since %s, when the game started sending them; older desktop builds never send)" % began)
print()
print("Players:   %d  (%d new)  - installs: two browsers or web + desktop count twice" % (len(installs), len(new)))
print("Sittings:  %d  (%.1f per player; relaunches within %d min merged: %d launches)" % (len(sittings), len(sittings) / len(installs), RESTART // 60, len(rows)))
print("Sitting:   median %s, average %s, longest %s" % (hm(statistics.median(sit)), hm(sum(sit) / len(sit)), hm(max(sit))))
print("           %s of sittings under 5 min, %s over an hour" % (pct(sum(s < 300 for s in sit), len(sit)), pct(sum(s >= 3600 for s in sit), len(sit))))
print("Play time: %s in total" % hm(sum(secs)))
print()
per = defaultdict(float)
for r in rows:
    per[r["install"]] += r["secs"]
tot = sorted(per.values(), reverse=True)
print("PER PLAYER (total play time)")
print("  median %s; %d played over an hour, %d over 3 hours" % (hm(statistics.median(tot)), sum(v >= 3600 for v in tot), sum(v >= 10800 for v in tot)))
print("  top 5: " + ", ".join(hm(v) for v in tot[:5]))
top_share = sum(tot[:max(1, len(tot) // 10)]) / max(sum(tot), 1)
print("  the top 10%% of players are %s of all play time" % pct(top_share, 1))
print()
print("PLAYERS PER DAY")
per_day = defaultdict(set)
for r in rows:
    per_day[r["day"]].add(r["install"])
top = max(len(v) for v in per_day.values())
for d in sorted(per_day):
    print("  %s  %3d  %s" % (d, len(per_day[d]), bar(len(per_day[d]) / top)))
print()
print("COMING BACK (players whose first day was long enough ago)")
for label, gap in (("next day", 1), ("within a week", 7)):
    pool = [i for i, d in first.items() if d <= time.strftime("%Y-%m-%d", time.gmtime(time.time() - gap * 86400)) and d >= since]
    back = 0
    for i in pool:
        d0 = time.mktime(time.strptime(first[i], "%Y-%m-%d"))
        later = [time.mktime(time.strptime(d, "%Y-%m-%d")) for d in seen[i] if d > first[i]]
        if any(0 < (t - d0) / 86400 <= gap + 0.01 for t in later):
            back += 1
    print("  came back %-14s %s  (%d of %d)" % (label + ":", pct(back, len(pool)), back, len(pool)))
print()
t = Counter()
for d in data:
    for k, v in d.get("t", {}).items():
        t[k] += v
main = ["ride", "workshop", "replay", "garage", "community", "menu"]
total = sum(t[k] for k in main) or 1
print("WHAT THE TIME GOES ON")
for k in sorted(main, key=lambda k: -t[k]):
    print("  %-10s %6s  %-9s %s" % (k, pct(t[k], total), hm(t[k]), bar(t[k] / total)))
print("  (also: online %s of the time, in a train %s)" % (pct(t["online"], total), pct(t["train"], total)))
ride_in = t["ride_keys"] + t["ride_pad"]
print()
print("RIDING WITH:  keyboard %s, controller %s" % (pct(t["ride_keys"], ride_in), pct(t["ride_pad"], ride_in)))
maps = Counter()
for d in data:
    for k, v in d.get("maps", {}).items():
        maps[k] += v
if maps:
    print()
    print("MAPS (riding time)")
    mt = sum(maps.values()) or 1
    for k, v in maps.most_common():
        print("  %-12s %6s  %s" % (k, pct(v, mt), bar(v / mt)))
n = Counter()
for d in data:
    for k, v in d.get("n", {}).items():
        if k != "sessions_before":
            n[k] += v
hours = t["ride"] / 3600.0
if hours > 0:
    print()
    print("PER HOUR OF RIDING:  %.0f crashes, %.0f big airs (1 s+)" % (n["crash"] / hours, n["big_air"] / hours))
latest = {}
for r, d in zip(rows, data):
    latest[r["install"]] = (r, d)
print()
print("OPTIONS IN USE (share of players, latest session)")
flags = Counter()
for r, d in latest.values():
    for k, v in d.get("flags", {}).items():
        if v is True:
            flags[k] += 1
for k, v in flags.most_common():
    print("  %-17s %s" % (k, pct(v, len(latest))))
print()
print("PLATFORMS:  " + ", ".join("%s %s" % (k, pct(v, len(latest))) for k, v in Counter(r["os"] for r, _ in latest.values()).most_common()))
print("VERSIONS:   " + ", ".join("%s (%d)" % kv for kv in Counter(r["version"] for r, _ in latest.values()).most_common(5)))
'''


def main():
    args = sys.argv[1:]
    days = int(args[0]) if args and args[0].isdigit() else 14
    if "--db" in args:
        import subprocess
        path = args[args.index("--db") + 1]
        subprocess.run([sys.executable, "-c", REPORT, path, str(days)], check=False)
        return
    import paramiko
    details = os.environ.get("VPS_DETAILS", os.path.join(ROOT, "vpsdetails.txt"))
    txt = open(details, encoding="utf-8", errors="ignore").read()
    host = re.search(r"Main IP:\s*(\S+)", txt).group(1)
    pw = re.search(r"Root/Administrator Password:\s*(\S+)", txt).group(1)
    c = paramiko.SSHClient()
    c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    c.connect(host, username="root", password=pw, timeout=20, allow_agent=False, look_for_keys=False)
    db = DBS["beta" if "--beta" in args else "prod"]
    stdin, out, err = c.exec_command("python3 - %s %d" % (db, days), timeout=120)
    stdin.write(REPORT)
    stdin.channel.shutdown_write()
    print((out.read() + err.read()).decode(errors="replace").replace(host, "<vps>"), end="")


if __name__ == "__main__":
    main()
