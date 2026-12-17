#!/bin/sh
# Exports the "Web" preset (no-threads template) to build/web/index.html.
# Usage: ./build_web.sh [--debug] [--serve [port]]
G="${GODOT:-/c/Users/dev/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe}"
ROOT="$(cd "$(dirname "$0")" && pwd)"
MODE="--export-release"
SERVE=""; PORT=8060
while [ $# -gt 0 ]; do
  case "$1" in
    --debug) MODE="--export-debug" ;;
    --serve) SERVE=1; case "$2" in [0-9]*) PORT="$2"; shift ;; esac ;;
  esac
  shift
done
mkdir -p "$ROOT/build/web"
# build number just for the export (as deploy_desktop.sh), 0 again afterwards
INFO="$ROOT/scripts/build_info.gd"
trap 'sed -i "s/^const VERSION := .*/const VERSION := 0/" "$INFO"' EXIT
sed -i "s/^const VERSION := .*/const VERSION := $(date -u +%Y%m%d%H%M)/" "$INFO"
"$G" --headless --path "$ROOT" $MODE "Web" "$ROOT/build/web/index.html" 2>&1 | grep -vE "^(Godot Engine|OpenGL API)|^$"
[ -f "$ROOT/build/web/index.html" ] || { echo "EXPORT FAILED: build/web/index.html missing"; exit 1; }
cp "$ROOT/web/shader_bank.js" "$ROOT/web/shader_bank.json" "$ROOT/build/web/"      # (tools/web_shaders.py)
ls -la "$ROOT/build/web"
if [ -n "$SERVE" ]; then
  echo "Serving http://localhost:$PORT/ (Ctrl+C to stop)"
  cd "$ROOT/build/web" && python -m http.server "$PORT"
fi
