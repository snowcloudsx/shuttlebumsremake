"""Public status page (site/status, served at /status/ on the game's site): what's being worked on.

    python tools/status.py [--now "text"] [--log "text"] [--steps "a|b|c"] [--done N ...] [--doing N] [--idle] [--page]

- steps are numbered from 1; --doing N also marks everything before it done
- everyone can read it: plain words for players, no server, account or file details
- --page uploads index.html too; the host and password come from vpsdetails.txt (VPS_DETAILS) and are never printed
"""
import argparse, json, os, re, time
import paramiko

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DETAILS = os.environ.get("VPS_DETAILS", os.path.join(ROOT, "vpsdetails.txt"))
REMOTE = "/srv/mtb/web/status"
LOCAL = os.path.join(ROOT, "site", "status")
DATA = os.path.join(LOCAL, "status.json")

ap = argparse.ArgumentParser()
ap.add_argument("--now"); ap.add_argument("--log"); ap.add_argument("--steps")
ap.add_argument("--done", type=int, nargs="*", default=[]); ap.add_argument("--doing", type=int)
ap.add_argument("--idle", action="store_true"); ap.add_argument("--page", action="store_true")
a = ap.parse_args()

d = json.load(open(DATA, encoding="utf-8")) if os.path.exists(DATA) else {"steps": [], "log": []}
d["updated"] = int(time.time())
d["working"] = not a.idle
if a.steps:
    d["steps"] = [{"text": s.strip(), "state": "todo"} for s in a.steps.split("|")]
for i, s in enumerate(d["steps"], 1):
    if a.doing:
        s["state"] = "done" if i < a.doing else "doing" if i == a.doing else "todo"
    if i in a.done:
        s["state"] = "done"
if a.now is not None:
    d["now"] = a.now
if a.log:
    d["log"] = (d["log"] + [{"t": d["updated"], "text": a.log}])[-30:]
json.dump(d, open(DATA, "w", encoding="utf-8"), indent=1, ensure_ascii=False)

txt = open(DETAILS, encoding="utf-8", errors="ignore").read()
c = paramiko.SSHClient()
c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
c.connect(re.search(r"Main IP:\s*(\S+)", txt).group(1), username="root",
          password=re.search(r"Root/Administrator Password:\s*(\S+)", txt).group(1),
          timeout=20, allow_agent=False, look_for_keys=False)
c.exec_command("mkdir -p " + REMOTE)[1].channel.recv_exit_status()
sftp = c.open_sftp()
for name in (["index.html"] if a.page else []) + ["status.json"]:
    sftp.put(os.path.join(LOCAL, name), f"{REMOTE}/{name}.tmp")
    sftp.chmod(f"{REMOTE}/{name}.tmp", 0o644)
    sftp.posix_rename(f"{REMOTE}/{name}.tmp", f"{REMOTE}/{name}")
c.close()
print("status updated")
