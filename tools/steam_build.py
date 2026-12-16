"""Builds the Steam version of Loam (Windows and Linux) into build/steam/ and checks it.

    python tools/steam_build.py                                   # build and check
    python tools/steam_build.py --app 123 --windows 124 --linux 125   # ...and write the upload script

Uploads nothing. With the app and depot numbers from Steamworks it also writes
build/steam/app_build.vdf; upload with Valve's tool yourself:
    steamcmd +login <you> +run_app_build <full path>/build/steam/app_build.vdf +quit
See STEAM.md for the rest of the submission list.
"""
import argparse, os, re, shutil, struct, subprocess, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = os.environ.get("GODOT", r"C:/Users/dev/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe")
OUT = os.path.join(ROOT, "build", "steam")
TARGETS = [("Steam Windows", "windows", "loam.exe"), ("Steam Linux", "linux", "loam.x86_64")]
# nothing from these may ship
BAD = re.compile(r"^(server|site|tools|assets_src|build|core|inspiration|MAPS)/|vpsdetails|\.env|\.(py|sh|md|db|tmp|blend|fbx)$", re.I)


def godot(*args):
    r = subprocess.run([GODOT, "--headless", "--audio-driver", "Dummy", "--path", ROOT, *args],
                       capture_output=True, text=True, errors="replace")
    return r.stdout + r.stderr


def pck_files(path):
    """The paths inside a .pck."""
    with open(path, "rb") as f:
        magic, ver, _, _, _, flags, base = struct.unpack("<4sIIIIIQ", f.read(32))
        if magic != b"GDPC":
            sys.exit("not a pck: " + path)
        if ver >= 3:
            f.seek(struct.unpack("<Q", f.read(8))[0])
        else:
            f.read(64)
        for _ in range(struct.unpack("<I", f.read(4))[0]):
            n = struct.unpack("<I", f.read(4))[0]
            name = f.read(n).rstrip(b"\0").decode("utf-8").removeprefix("res://")
            _, size = struct.unpack("<QQ", f.read(16))
            f.read(20)
            yield name, size


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--app")
    ap.add_argument("--windows")
    ap.add_argument("--linux")
    a = ap.parse_args()
    shutil.rmtree(OUT, ignore_errors=True)
    problems = []
    for preset, folder, exe in TARGETS:
        d = os.path.join(OUT, folder)
        os.makedirs(d)
        log = godot("--export-release", preset, os.path.join(d, exe))
        pck = os.path.join(d, "loam.pck")
        if not os.path.isfile(os.path.join(d, exe)) or not os.path.isfile(pck):
            sys.exit("EXPORT FAILED: %s\n%s" % (preset, log[-3000:]))
        out = godot("--script", "res://tools/write_licences.gd", "--", os.path.join(d, "THIRD_PARTY_LICENSES.txt"))
        if "LICENCES" not in out:
            problems.append("no licence file for %s: %s" % (preset, out[-400:]))
        files = list(pck_files(pck))
        bad = [n for n, _ in files if BAD.search(n)]
        problems += ["%s ships %s" % (preset, n) for n in bad]
        size = sum(os.path.getsize(os.path.join(d, f)) for f in os.listdir(d))
        print("%s: %s, %.0f MB, %d files in the pack, %d that shouldn't be" % (
            preset, ", ".join(sorted(os.listdir(d))), size / 1e6, len(files), len(bad)))
    if a.app:
        depots = [(x, f) for x, f in ((a.windows, "windows"), (a.linux, "linux")) if x]
        body = "".join('\t\t"%s"\n\t\t{\n\t\t\t"FileMapping"\n\t\t\t{\n\t\t\t\t"LocalPath" "%s/*"\n\t\t\t\t"DepotPath" "."\n\t\t\t\t"recursive" "1"\n\t\t\t}\n\t\t}\n'
                       % (x, f) for x, f in depots)
        with open(os.path.join(OUT, "app_build.vdf"), "w", newline="\n") as f:
            f.write('"AppBuild"\n{\n\t"AppID" "%s"\n\t"Desc" "Loam"\n\t"ContentRoot" "."\n\t"BuildOutput" "output"\n\t"Depots"\n\t{\n%s\t}\n}\n' % (a.app, body))
        print("wrote build/steam/app_build.vdf")
    if problems:
        sys.exit("NOT READY:\n  " + "\n  ".join(problems[:40]))
    print("OK: build/steam/ is ready to upload")


if __name__ == "__main__":
    main()
