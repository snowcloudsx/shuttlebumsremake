#!/bin/sh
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
"$G" --headless --path "$ROOT" --export-release "Windows Desktop" "$OUT/shuttlebums.exe" 2>&1 \
  | grep -E "ERROR|WARNING: .*export" || true
[ -f "$OUT/shuttlebums.pck" ] || { echo "EXPORT FAILED: $OUT/shuttlebums.pck missing"; exit 1; }
restore

PCK="shuttlebums-$V.pck"
cp "$OUT/shuttlebums.pck" "$OUT/$PCK"
SIZE=$(wc -c < "$OUT/$PCK" | tr -d ' ')
SHA=$(sha256sum "$OUT/$PCK" | cut -d' ' -f1)
ENGINE=$("$G" --version | sed -E 's/^([0-9]+\.[0-9]+(\.[0-9]+)?).*/\1/')
case "$ENGINE" in *.*.*) ;; *) ENGINE="$ENGINE.0" ;; esac
printf '{"version": %s, "pck": "%s", "size": %s, "sha256": "%s", "engine": "%s"}\n' \
  "$V" "$PCK" "$SIZE" "$SHA" "$ENGINE" > "$OUT/version.json"
cat "$OUT/version.json"

# full game for new players: <site>/desktop/shuttlebums-<channel>.zip (exe + pack)
(cd "$OUT" && python -c "import zipfile,sys
with zipfile.ZipFile(sys.argv[1], 'w', zipfile.ZIP_DEFLATED) as z:
    [z.write(f, 'ShuttlebumsMTB/' + f) for f in ('shuttlebums.exe', 'shuttlebums.pck')]" "shuttlebums-$CH.zip")

# pack first, then version.json (renamed into place, so clients never see a half upload)
ssh "root@$VPS" "mkdir -p $REMOTE"
scp "$OUT/$PCK" "root@$VPS:$REMOTE/$PCK"
scp "$OUT/shuttlebums-$CH.zip" "root@$VPS:$REMOTE/shuttlebums-$CH.zip.tmp"
scp "$OUT/version.json" "root@$VPS:$REMOTE/version.json.tmp"
ssh "root@$VPS" "cd $REMOTE && chmod 644 $PCK version.json.tmp shuttlebums-$CH.zip.tmp && mv shuttlebums-$CH.zip.tmp shuttlebums-$CH.zip   && mv version.json.tmp version.json \
  && ls -1t shuttlebums-*.pck | tail -n +4 | xargs -r rm -f"
echo "published desktop build $V to $CH ($REMOTE)"
