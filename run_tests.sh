#!/bin/sh
# Runs the physics scenario suite in a window. Usage: ./run_tests.sh [shot_dir] [extra args...]
G="${GODOT:-/c/Users/dev/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe}"
DIR="${1:-$(pwd)/build/shots}"; shift 2>/dev/null
mkdir -p "$DIR"
"$G" --path "$(dirname "$0")" -- --autotest "$DIR" "$@" 2>&1 | grep -vE "^(Godot Engine|OpenGL API)|^$"
