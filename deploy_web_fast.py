"""Faster web deploy: export the Web preset and publish it to the live site, sending only what changed.

    python deploy_web_fast.py

- one SSH login (paramiko); host and root password from the gitignored vpsdetails.txt
  (VPS_DETAILS overrides the path), never printed
- files whose sha256 matches the live copy are hard-linked into the new site instead of uploaded
  (the 39 MB engine .wasm only changes with the Godot version); changed ones go up gzip-compressed
- staged in /srv/mtb/web.new, checked, then swapped in; the old site is kept as /srv/mtb/web.prev
  (the desktop downloads, the download page and the Spotify callback page inside the web root carry over)
"""
import gzip, hashlib, io, os, re, shutil, subprocess, sys, time

import paramiko

ROOT = os.path.dirname(os.path.abspath(__file__))
GODOT = os.environ.get("GODOT", r"C:/Users/dev/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe")
DETAILS = os.environ.get("VPS_DETAILS", r"C:/Users/dev/shuttlebumsremake/vpsdetails.txt")
SITE = "/srv/mtb/web"
DOMAIN = "dirt.schoolcalender.org"


def log(msg):
    print(f"[{time.strftime('%H:%M:%S')}] {msg}", flush=True)


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(1 << 20), b""):
            h.update(block)
    return h.hexdigest()


def main():
    t0 = time.time()
    out = os.path.join(ROOT, "build", "web")
    shutil.rmtree(out, ignore_errors=True)
    os.makedirs(out)
    # the build number (UTC YYYYMMDDHHMM) goes into scripts/build_info.gd just for the export, like
    # deploy_desktop.sh, so the play stats can tell web builds apart (they reported 0); 0 goes back after
    version = time.strftime("%Y%m%d%H%M", time.gmtime())
    info = os.path.join(ROOT, "scripts", "build_info.gd")
    src = open(info, encoding="utf-8", newline="").read()
    open(info, "w", encoding="utf-8", newline="").write(re.sub(r"(?m)^const VERSION := .*$", "const VERSION := " + version, src))
    log("exporting web build " + version)
    try:
        r = subprocess.run([GODOT, "--headless", "--path", ROOT, "--export-release", "Web", os.path.join(out, "index.html")],
                           capture_output=True, text=True, errors="replace")
    finally:
        open(info, "w", encoding="utf-8", newline="").write(src)
    for line in (r.stdout + r.stderr).splitlines():
        if "ERROR" in line:
            print(line)
    if not os.path.isfile(os.path.join(out, "index.html")):
        sys.exit("EXPORT FAILED: build/web/index.html missing")
    for f in ("shader_bank.js", "shader_bank.json"):      # keeps the page from freezing (tools/web_shaders.py makes the list)
        shutil.copy(os.path.join(ROOT, "web", f), out)
    files = {f: sha256(os.path.join(out, f)) for f in sorted(os.listdir(out)) if os.path.isfile(os.path.join(out, f))}

    txt = open(DETAILS, encoding="utf-8", errors="ignore").read()
    host = re.search(r"Main IP:\s*(\S+)", txt).group(1)
    pw = re.search(r"Root/Administrator Password:\s*(\S+)", txt).group(1)
    c = paramiko.SSHClient()
    c.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    c.connect(host, username="root", password=pw, timeout=20, allow_agent=False, look_for_keys=False)
    c.get_transport().default_window_size = 8 << 20

    def run(cmd):
        _, o, e = c.exec_command(cmd, timeout=600)
        code = o.channel.recv_exit_status()
        res = o.read().decode(errors="replace").strip()
        if code != 0:
            raise SystemExit(f"remote step failed ({code}): {e.read().decode(errors='replace')[-2000:].replace(host, '<vps>')}")
        return res

    live = {}
    for line in run(f"cd {SITE} && find . -maxdepth 1 -type f -printf '%f\\0' | xargs -0 -r sha256sum").splitlines():
        h, name = line.split(None, 1)
        live[name.strip()] = h
    run(f"rm -rf {SITE}.new && mkdir -p {SITE}.new")
    sftp = c.open_sftp()
    sent = 0
    for f, h in files.items():
        if live.get(f) == h:
            run(f"ln '{SITE}/{f}' '{SITE}.new/{f}'")
            continue
        buf = io.BytesIO()
        with open(os.path.join(out, f), "rb") as src, gzip.GzipFile(fileobj=buf, mode="wb", compresslevel=6) as g:
            shutil.copyfileobj(src, g, 1 << 20)
        with sftp.open(f"{SITE}.new/{f}.gz", "wb") as dst:
            dst.set_pipelined(True)
            dst.write(buf.getvalue())
        run(f"gzip -dc '{SITE}.new/{f}.gz' > '{SITE}.new/{f}' && rm -f '{SITE}.new/{f}.gz'")
        sent += len(buf.getvalue())
        log(f"uploaded {f}: {len(buf.getvalue()) / 1e6:.1f} MB")
    sftp.close()
    log(f"{len(files)} files, {sum(1 for f in files if live.get(f) == files[f])} unchanged (linked), {sent / 1e6:.1f} MB sent")
    check = {}
    for line in run(f"cd {SITE}.new && sha256sum " + " ".join(f"'{f}'" for f in files)).splitlines():
        h, name = line.split(None, 1)
        check[name.strip()] = h
    bad = [f for f in files if check.get(f) != files[f]]
    if bad:
        sys.exit(f"CHECKSUM MISMATCH, not swapping: {bad}")
    run(f"for d in desktop download spotify-connect status; do [ -d {SITE}/$d ] && cp -al {SITE}/$d {SITE}.new/; done; true")
    run(f"cd /srv/mtb && rm -rf web.prev && (test -d web && mv web web.prev || true) && mv web.new web && chmod -R a+rX web")
    code = run(f"curl -s -o /dev/null -w '%{{http_code}}' --resolve {DOMAIN}:443:127.0.0.1 https://{DOMAIN}/")
    c.close()
    log(f"web site live (HTTPS {code}) in {time.time() - t0:.0f} s")


if __name__ == "__main__":
    main()
