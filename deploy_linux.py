"""Native Linux download: exports the "Linux" preset and publishes Loam/loam.x86_64 (one file: the
game pack is embedded, since 2026-12-13) as <remote>/loam-linux.tar.gz (prod: /srv/mtb/web/desktop, linked from the download page).

    python deploy_linux.py [beta|prod] [--version N] [--page]

- --version: the build number to stamp (default: the channel's current desktop version.json, so the
  Linux build matches the Windows one; else the current UTC time)
- --page: also upload site/download/index.html to the web root's download page (prod only; the old
  page is kept as index.html.prev)
- the Linux build does not update itself (Updater is Windows-only): players download it again
- host and root password come from the gitignored vpsdetails.txt (VPS_DETAILS overrides the path)
  and are never printed
"""
import io, json, os, re, shutil, subprocess, sys, tarfile, time
from datetime import datetime, timezone

import paramiko

ROOT = os.path.dirname(os.path.abspath(__file__))
GODOT = os.environ.get("GODOT", os.path.expanduser("~/.local/bin/godot"))
DETAILS = os.environ.get("VPS_DETAILS", os.path.join(ROOT, "vpsdetails.txt"))
REMOTES = {"beta": "/srv/mtb/beta/desktop", "prod": "/srv/mtb/web/desktop"}
PAGE_REMOTE = "/srv/mtb/web/download/index.html"


def log(msg):
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


def export(version):
    info = os.path.join(ROOT, "scripts", "build_info.gd")
    src = open(info, encoding="utf-8", newline="").read()
    out = os.path.join(ROOT, "build", "linux")
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(out)
    try:
        open(info, "w", encoding="utf-8", newline="").write(re.sub(r"(?m)^const VERSION := .*$", f"const VERSION := {version}", src))
        r = subprocess.run([GODOT, "--headless", "--path", ROOT, "--export-release", "Linux",
                            os.path.join(out, "loam.x86_64")], capture_output=True, text=True, errors="replace")
        for line in (r.stdout + r.stderr).splitlines():
            if "ERROR" in line or re.search(r"WARNING: .*export", line):
                print(line)
    finally:
        open(info, "w", encoding="utf-8", newline="").write(src)
    exe = os.path.join(out, "loam.x86_64")
    if not os.path.isfile(exe):
        sys.exit("EXPORT FAILED: build/linux/loam.x86_64 missing")
    if os.path.isfile(os.path.join(out, "loam.pck")):
        sys.exit("EXPORT FAILED: loose loam.pck: the Linux preset should embed it (binary_format/embed_pck)")
    return out


def main():
    args = sys.argv[1:]
    ch = args[0] if args and not args[0].startswith("--") else "beta"
    if ch not in REMOTES:
        sys.exit("usage: deploy_linux.py [beta|prod] [--version N] [--page]")
    remote = REMOTES[ch]
    t0 = time.time()

    txt = open(DETAILS, encoding="utf-8", errors="ignore").read()
    host = re.search(r"Main IP:\s*(\S+)", txt).group(1)
    pw = re.search(r"Root/Administrator Password:\s*(\S+)", txt).group(1)
    c = paramiko.SSHClient()
    c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    c.connect(host, username="root", password=pw, timeout=20, allow_agent=False, look_for_keys=False)
    tr = c.get_transport()
    tr.default_window_size = 8 << 20

    def run(cmd):
        _, o, e = c.exec_command(cmd, timeout=600)
        code = o.channel.recv_exit_status()
        res = o.read().decode(errors="replace").strip()
        if code != 0:
            raise SystemExit(f"remote step failed ({code}): {e.read().decode(errors='replace')[-2000:].replace(host, '<vps>')}")
        return res

    if "--version" in args:
        version = args[args.index("--version") + 1]
    else:
        cur = run(f"cat {remote}/version.json 2>/dev/null || true")
        try:
            version = str(json.loads(cur)["version"])
        except (ValueError, KeyError):
            version = datetime.now(timezone.utc).strftime("%Y%m%d%H%M")
    log(f"exporting Linux build {version}")
    out = export(version)

    buf = io.BytesIO()
    with tarfile.open(fileobj=buf, mode="w:gz", compresslevel=6) as tf:
        for f in ("loam.x86_64",):
            ti = tf.gettarinfo(os.path.join(out, f), arcname=f"Loam/{f}")
            ti.uid = ti.gid = 0
            ti.uname = ti.gname = ""
            ti.mode = 0o755 if f.endswith(".x86_64") else 0o644
            with open(os.path.join(out, f), "rb") as fh:
                tf.addfile(ti, fh)
    data = buf.getvalue()
    sftp = c.open_sftp()
    run(f"mkdir -p {remote}")
    t = time.time()
    with sftp.open(f"{remote}/loam-linux.tar.gz.tmp", "wb") as f:
        f.set_pipelined(True)
        f.write(data)
    log(f"uploaded loam-linux.tar.gz: {len(data) / 1e6:.1f} MB in {time.time() - t:.0f} s")
    run(f"cd {remote} && tar -tzf loam-linux.tar.gz.tmp >/dev/null && chmod 644 loam-linux.tar.gz.tmp"
        f" && mv loam-linux.tar.gz.tmp loam-linux.tar.gz")

    if "--page" in args:
        if ch != "prod":
            sys.exit("--page only for prod")
        page = os.path.join(ROOT, "site", "download", "index.html")
        run(f"mkdir -p {os.path.dirname(PAGE_REMOTE)} && (cp -p {PAGE_REMOTE} {PAGE_REMOTE}.prev 2>/dev/null || true)")
        sftp.put(page, PAGE_REMOTE + ".tmp")
        run(f"chmod 644 {PAGE_REMOTE}.tmp && mv {PAGE_REMOTE}.tmp {PAGE_REMOTE}")
        log("download page updated")
    sftp.close()
    c.close()
    log(f"published Linux build {version} to {ch} ({remote}/loam-linux.tar.gz) in {time.time() - t0:.0f} s")


if __name__ == "__main__":
    main()
