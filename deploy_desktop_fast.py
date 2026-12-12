"""Faster desktop deploy: the same result as deploy_desktop.sh, with far less uploaded.

    python deploy_desktop_fast.py [beta|prod]          (default beta)

- one SSH login (paramiko) for everything; the host and root password come from the gitignored
  vpsdetails.txt (VPS_DETAILS overrides the path) and are never printed
- the game pack goes up once, gzip-compressed (deploy_desktop.sh sent it twice: alone and in the zip)
- loam.exe only goes up when it changed (the server compares it with the exe in its current zip)
- the full-game zip for new players is built on the server from that exe + the new pack
- pack checked by sha256 on the server before version.json is swapped in (clients never see a
  half upload); old packs pruned to the newest three; prod also refreshes shuttlebums-prod.zip
"""
import gzip, hashlib, io, json, os, re, shutil, subprocess, sys, time
from datetime import datetime, timezone

import paramiko

ROOT = os.path.dirname(os.path.abspath(__file__))
GODOT = os.environ.get("GODOT", r"C:/Users/dev/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe")
DETAILS = os.environ.get("VPS_DETAILS", r"C:/Users/dev/shuttlebumsremake/vpsdetails.txt")
REMOTES = {"beta": "/srv/mtb/beta/desktop", "prod": "/srv/mtb/web/desktop"}


def log(msg):
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def export(version):
    info = os.path.join(ROOT, "scripts", "build_info.gd")
    src = open(info, encoding="utf-8", newline="").read()
    out = os.path.join(ROOT, "build", "desktop")
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(out)
    try:
        open(info, "w", encoding="utf-8", newline="").write(re.sub(r"(?m)^const VERSION := .*$", f"const VERSION := {version}", src))
        r = subprocess.run([GODOT, "--headless", "--path", ROOT, "--export-release", "Windows Desktop",
                            os.path.join(out, "loam.exe")], capture_output=True, text=True, errors="replace")
        for line in (r.stdout + r.stderr).splitlines():
            if "ERROR" in line or re.search(r"WARNING: .*export", line):
                print(line)
    finally:
        open(info, "w", encoding="utf-8", newline="").write(src)
    if not os.path.isfile(os.path.join(out, "loam.pck")):
        sys.exit("EXPORT FAILED: build/desktop/loam.pck missing")
    return out


def main():
    ch = sys.argv[1] if len(sys.argv) > 1 else "beta"
    if ch not in REMOTES:
        sys.exit("usage: deploy_desktop_fast.py [beta|prod]")
    remote = REMOTES[ch]
    t0 = time.time()
    version = datetime.now(timezone.utc).strftime("%Y%m%d%H%M")
    log(f"exporting build {version}")
    out = export(version)
    pck_name = f"loam-{version}.pck"
    pck = os.path.join(out, "loam.pck")
    exe = os.path.join(out, "loam.exe")
    engine = subprocess.run([GODOT, "--version"], capture_output=True, text=True).stdout.strip()
    engine = re.match(r"(\d+\.\d+(?:\.\d+)?)", engine).group(1)
    if engine.count(".") == 1:
        engine += ".0"
    pck_sha = sha256(pck)
    meta = {"version": int(version), "pck": pck_name, "size": os.path.getsize(pck), "sha256": pck_sha, "engine": engine}
    log("exported: " + json.dumps(meta))

    txt = open(DETAILS, encoding="utf-8", errors="ignore").read()
    host = re.search(r"Main IP:\s*(\S+)", txt).group(1)
    pw = re.search(r"Root/Administrator Password:\s*(\S+)", txt).group(1)
    c = paramiko.SSHClient()
    c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    c.connect(host, username="root", password=pw, timeout=20, allow_agent=False, look_for_keys=False)
    tr = c.get_transport()
    tr.default_window_size = 8 << 20
    tr.packetizer.REKEY_BYTES = pow(2, 40)
    tr.packetizer.REKEY_PACKETS = pow(2, 40)

    def run(cmd):
        _, o, e = c.exec_command(cmd, timeout=600)
        code = o.channel.recv_exit_status()
        res = o.read().decode(errors="replace").strip()
        if code != 0:
            raise SystemExit(f"remote step failed ({code}): {e.read().decode(errors='replace')[-2000:].replace(host, '<vps>')}")
        return res

    sftp = c.open_sftp()

    def put_gz(local, remote_path, label):
        buf = io.BytesIO()
        with open(local, "rb") as f, gzip.GzipFile(fileobj=buf, mode="wb", compresslevel=6) as g:
            shutil.copyfileobj(f, g, 1 << 20)
        data = buf.getvalue()
        t = time.time()
        with sftp.open(remote_path + ".gz", "wb") as f:
            f.set_pipelined(True)
            f.write(data)
        log(f"uploaded {label}: {len(data) / 1e6:.1f} MB (from {os.path.getsize(local) / 1e6:.1f} MB) in {time.time() - t:.0f} s")
        run(f"gzip -dc '{remote_path}.gz' > '{remote_path}' && rm -f '{remote_path}.gz'")

    run(f"mkdir -p {remote}")
    # the exe: reuse the one inside the current zip when it's the same file
    exe_sha = sha256(exe)
    have = run(f"""cd {remote} && python3 - <<'EOF'
import hashlib, os, zipfile
z = 'loam-{ch}.zip'
h = ''
if os.path.exists('loam.exe'):
    h = hashlib.sha256(open('loam.exe', 'rb').read()).hexdigest()
if h != '{exe_sha}' and os.path.exists(z):
    with zipfile.ZipFile(z) as zf:
        if 'Loam/loam.exe' in zf.namelist():
            d = zf.read('Loam/loam.exe')
            if hashlib.sha256(d).hexdigest() == '{exe_sha}':
                open('loam.exe', 'wb').write(d)
                h = '{exe_sha}'
print(h)
EOF""")
    if have == exe_sha:
        log("loam.exe unchanged on the server: not uploaded")
    else:
        put_gz(exe, f"{remote}/loam.exe", "loam.exe (changed)")
    put_gz(pck, f"{remote}/{pck_name}", "game pack")
    got = run(f"sha256sum {remote}/{pck_name} | cut -d' ' -f1")
    if got != pck_sha:
        sys.exit("pack checksum mismatch on the server: not published")

    # full-game zip built on the server, then version.json last (renamed into place)
    with sftp.open(f"{remote}/version.json.tmp", "w") as f:
        f.write(json.dumps(meta) + "\n")
    relink = ""
    if ch == "prod":     # the old download name some links still use
        relink = " && ln -f loam-prod.zip shuttlebums-prod.zip.tmp && mv shuttlebums-prod.zip.tmp shuttlebums-prod.zip"
    run(f"""cd {remote} && python3 - <<'EOF'
import zipfile
with zipfile.ZipFile('loam-{ch}.zip.tmp', 'w', zipfile.ZIP_DEFLATED) as z:
    z.write('loam.exe', 'Loam/loam.exe')
    z.write('{pck_name}', 'Loam/loam.pck')
EOF
chmod 644 {pck_name} loam.exe loam-{ch}.zip.tmp version.json.tmp && mv loam-{ch}.zip.tmp loam-{ch}.zip && mv version.json.tmp version.json{relink} && (ls -1t loam-*.pck | tail -n +4 | xargs -r rm -f)""")
    sftp.close()
    c.close()
    log(f"published desktop build {version} to {ch} ({remote}) in {time.time() - t0:.0f} s")


if __name__ == "__main__":
    main()
