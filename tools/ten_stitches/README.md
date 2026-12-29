# Ten Stitches: how the trail is made

The whole trail is `assets/maps/ten_stitches.bin`. It is built from the scripts here, never edited by hand:

    sh tools/ten_stitches/make.sh /some/empty/folder        # about 15 s; needs python3 with numpy, and godot

1. `dump_noise.gd` writes the Forest world's own hills; `route.py` walks the line down them (`LEGS`: length, steepness,
   which way) and `trail.py` cuts it in: width, camber, berms, worn lines, rollers, drops, jumps (25 cm ground).
2. `features.py` lays every rock, slab, root and log, section by section; `stones.py` makes their shapes; `signs.py`
   finds spots for the gate, posts and arrows. What you see is what you hit: collision is the same triangles.
3. `build.py` runs all that; `pack.gd` writes the .bin with simpler versions for further away.

Checking it (always with `XDG_DATA_HOME` set to a test folder; `STITCHES_TMP` = the build folder for check.py):

- `check.py`: rolls a wheel down every line and lists steps over 13 cm, then every curb over 5 cm on the ridden width.
- `ride.gd`: a test rider. `--from roots --to slab --runs 3 --skill 1.0 --bike v10|ktm --alt all|leap,spine`
  **`--human --bike dh27 --speed 8.5` is the one that counts**: late hands, drifts off line, never slows for rocks. The
  plain rider sees every stone coming and says everything is fine.
- `STITCHES_BARE=1 sh .../make.sh`: only the line and its banks. Ride that first when the route changes.
- `race_check.gd`: gate, 8 checkpoints, finish, ghost, a Workshop dig, saving (`--reload` on a second launch).
- `clear_check.gd`: nothing but the trail's own rocks stands in any line.
- `perf.gd`: frame times at real speed (needs a window). `shots.gd`: pictures from the riding camera.

Changing the route or the ground changes the map's fingerprint, so everyone's local best times on it start again.
