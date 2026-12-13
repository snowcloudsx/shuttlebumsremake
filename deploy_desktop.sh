#!/bin/sh
# RETIRED 2026-12-13: the Windows build is now one exe with the pack embedded, and the updater
# downloads that exe. This script only knows the two-file layout: use deploy_desktop_fast.py.
echo "deploy_desktop.sh is retired: use deploy_desktop_fast.py [beta|prod]" >&2
exit 1
# Builds the Windows desktop game and publishes its pack as an auto-update (scripts/updater.gd):
# desktop players whose game talks to that site get it in the background and install it on
# their next start (or "Restart now").
#
#   ./deploy_desktop.sh [beta|prod]        default beta
#
# Uploads to root@$VPS (set VPS to the server address) with scp/ssh: you'll be asked for the password
# unless an SSH key is set up. VERSION in scripts/build_info.gd is set only for the export.
set -e
CH="${1:-beta}"
VPS="${VPS:?set VPS to the server address, e.g. VPS=1.2.3.4 ./deploy_desktop.sh beta}"
case "$CH" in
  beta) REMOTE=/srv/mtb/beta/desktop ;;
  prod) REMOTE=/srv/mtb/web/desktop ;;
  *) echo "usage: $0 [beta|prod]"; exit 1 ;;
esac
G="${GODOT:-/c/Users/dev/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe}"
ROOT="$(cd "$(dirname "$0")" && pwd)"
OUT="$ROOT/build/desktop"
V=$(date -u +%Y%m%d%H%M)
INFO="$ROOT/scripts/build_info.gd"

restore() { sed -i "s/^const VERSION := .*/const VERSION := 0/" "$INFO"; }
trap restore EXIT
sed -i "s/^const VERSION := .*/const VERSION := $V/" "$INFO"

rm -rf "$OUT"; mkdir -p "$OUT"
"$G" --headless --path "$ROOT" --export-release "Windows Desktop" "$OUT/loam.exe" 2>&1 \
  | grep -E "ERROR|WARNING: .*export" || true
[ -f "$OUT/loam.pck" ] || { echo "EXPORT FAILED: $OUT/loam.pck missing"; exit 1; }
restore

PCK="loam-$V.pck"
cp "$OUT/loam.pck" "$OUT/$PCK"
SIZE=$(wc -c < "$OUT/$PCK" | tr -d ' ')
SHA=$(sha256sum "$OUT/$PCK" | cut -d' ' -f1)
ENGINE=$("$G" --version | sed -E 's/^([0-9]+\.[0-9]+(\.[0-9]+)?).*/\1/')
case "$ENGINE" in *.*.*) ;; *) ENGINE="$ENGINE.0" ;; esac
printf '{"version": %s, "pck": "%s", "size": %s, "sha256": "%s", "engine": "%s"}\n' \
  "$V" "$PCK" "$SIZE" "$SHA" "$ENGINE" > "$OUT/version.json"
cat "$OUT/version.json"

# full game for new players: <site>/desktop/loam-<channel>.zip (exe + pack)
(cd "$OUT" && python -c "import zipfile,sys
with zipfile.ZipFile(sys.argv[1], 'w', zipfile.ZIP_DEFLATED) as z:
    [z.write(f, 'Loam/' + f) for f in ('loam.exe', 'loam.pck')]" "loam-$CH.zip")

# pack first, then version.json (renamed into place, so clients never see a half upload)
ssh "root@$VPS" "mkdir -p $REMOTE"
scp "$OUT/$PCK" "root@$VPS:$REMOTE/$PCK"
scp "$OUT/loam-$CH.zip" "root@$VPS:$REMOTE/loam-$CH.zip.tmp"
scp "$OUT/version.json" "root@$VPS:$REMOTE/version.json.tmp"
ssh "root@$VPS" "cd $REMOTE && chmod 644 $PCK version.json.tmp loam-$CH.zip.tmp && mv loam-$CH.zip.tmp loam-$CH.zip   && mv version.json.tmp version.json \
  && ls -1t loam-*.pck | tail -n +4 | xargs -r rm -f"
echo "published desktop build $V to $CH ($REMOTE)"
