#!/bin/sh
# Runs the physics scenario suite (src/debug/autotest.gd) in a window, muted, with a throwaway
# save folder (build/test_userdata) so your own settings and maps are not read or changed.
#
#   ./run_tests.sh [shot_dir] [extra args...]
#   ./run_tests.sh build/shots --all              every scenario (default: a short core set)
#   ./run_tests.sh build/shots --only carve,pop
#
# Set GODOT to your Godot 4.7 console executable if it is somewhere else.
G="${GODOT:-/c/Users/dev/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe}"
DIR="${1:-$(pwd)/build/shots}"; shift 2>/dev/null
mkdir -p "$DIR" "$(pwd)/build/test_userdata"
DATA="$(cd "$(pwd)/build/test_userdata" && (pwd -W 2>/dev/null || pwd))"
APPDATA="$DATA" XDG_DATA_HOME="$DATA" \
  "$G" --audio-driver Dummy --path "$(dirname "$0")" -- --autotest "$DIR" "$@" 2>&1 \
  | grep -vE "^(Godot Engine|OpenGL API)|^$"
