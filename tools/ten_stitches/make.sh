#!/bin/sh
# Rebuilds assets/maps/ten_stitches.bin from scratch (python3 with numpy, and godot). Run from the project folder.
#   sh tools/ten_stitches/make.sh [folder for the in-between files]
set -e
T="${1:-${TMPDIR:-/tmp}/ten_stitches}"
mkdir -p "$T"
[ -f "$T/noise_big.raw" ] || godot --headless --path . --script tools/ten_stitches/dump_noise.gd -- "$T" > /dev/null
STITCHES_TMP="$T" python3 tools/ten_stitches/build.py
godot --headless --path . --script tools/ten_stitches/pack.gd -- "$T" | grep -v "^Godot\|^$"
