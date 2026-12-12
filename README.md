# Loam

A mountain-bike riding game made in **Godot 4.7** (GDScript). Ride generated maps, build your own
lines in the Workshop editor, race ghosts, dress your rider in the Garage, and ride with others
online. It runs on desktop (Windows) and in the browser.

## Getting started

1. Install **Godot 4.7.2** (standard build, not .NET).
2. Open Godot, choose **Import**, and pick `project.godot` in this folder.
3. Press **F5** (Run Project). The main scene is `src/game/main.tscn`.

The first open imports the assets (bike and helmet models, textures, sounds); that takes a minute.

## Where things are

Everything you write goes in `src/`, sorted by what part of the game it belongs to. Shaders sit
next to the scripts that use them.

| Folder | What's in it |
|---|---|
| `src/game/` | `main.tscn` + `main.gd` (the root of the game: startup, input, crash/reset, menus), `race.gd` (race mode), `ghost_rider.gd` (the race ghost) |
| `src/bike/` | `bike.gd`: the bike physics (one RigidBody3D with raycast wheels, suspension, tyres, rider torques); `bike.tscn` (its collision shapes + model); `bike_model.gd` (poses the visible V10 to match the physics); `bike_paint.gd` (Garage paint); tyre dust, tracks, ruts, contact shadow |
| `src/rider/` | the rider: `rider_motion.gd` (moves the rider's body on the bike, head aim, pose preview), posing (`rider.gd`), the sprung upper body (`rider_body.gd`), the skinned mesh and clothing (`rider_skin.gd`), body poses, crash ragdoll |
| `src/camera/` | chase camera and first-person helmet camera |
| `src/world/terrain/` | `terrain.gd`: the generated heightmap maps (Green Hills, Ridgelands, Badlands, Forest), sculpting, saving edits; jump / freeride shapes |
| `src/world/scenery/` | rocks, trees, undergrowth, trailside props, canopy light |
| `src/world/weather/` | weather and time of day (sky shader, sun, rain, snow) |
| `src/audio/` | ride sounds (generated in code), freehub, forest ambience |
| `src/ui/` | HUD, gauges, main menu, loading screen, touch controls, shared menu style (`ui_style.gd`), icons |
| `src/garage/` | the Garage (outfits, bike paint, outfit designer) and the body-pose editor |
| `src/workshop/` | the Workshop map editor (`build_mode.gd` + panel, features, prediction, blocks, traced lines) |
| `src/replay/` | `ride_replay.gd` (recording, playback, cameras, editing UI, video export), `replay_clip.gd` (frame data + the clip file format), `replay_timeline.gd` (the timeline bar), `replay_shots.gd` (filmer camera planning) |
| `src/online/` | accounts, community sharing, multiplayer, co-editing |
| `src/core/` | shared helpers: graphics settings, build number, desktop auto-updater, geometry utilities |
| `src/debug/` | test drives and benchmarks (`autotest.gd`), the physics test park and test pad |
| `assets/` | imported models, textures, fonts and sounds |
| `server/` | the Python share / multiplayer servers that run on the VPS (see `server/README.md`) |
| `site/` | the download page |
| `docs/ai-notes/` | working notes from the AI sessions that built most of this (history and design reasoning; file paths in them use the old flat `scripts/` layout) |

## How the game is put together

Open `src/game/main.tscn`. Every part of the game is a node in that scene:

```
Main                (main.gd)
├─ WorldEnvironment  sky + ambient light (Weather takes it over at runtime)
├─ Sun
├─ Weather           time of day, sky, rain/snow
├─ Ambience          birds, wind in the leaves, night sounds
├─ Terrain           the map
├─ Features          things built in the Workshop (jumps, wood, start flags)
├─ Scenery           (filled in code: rocks, props, trees, undergrowth)
├─ Bike              bike + rider physics and model
├─ Trails            (filled in code: tyre tracks, carve ruts)
├─ ChaseCam
├─ RideAudio
├─ Hud               gauges, pause menu, settings, main menu
├─ Community         sharing maps and outfits
├─ Replay
├─ TouchControls
├─ Workshop          the map editor
├─ Race
├─ Net               multiplayer connection
└─ NetHud            online chip, chat, other riders' names
```

**Startup.** Each of those nodes starts with *Process Mode = Disabled*. `Main._ready()` switches
them on one at a time and calls their `setup()` (the terrain's is `generate()`), drawing a frame of
the loading screen between the slow steps. So when you add a node that needs other nodes, give it
a `setup()` and call it from `main.gd` at the right step.

**Most content is generated in code.** The terrain, the rider's body, the sounds and most menus
are built by scripts at runtime. The editor previews the terrain, scenery and bike model (the
terrain sits ~35 m up: fly up with right mouse + E if the view starts underground), but the rider,
sounds and menus only appear when you run the game (F5). While it runs, the **Remote** tab of the Scene dock shows the live node tree, and
selecting a node shows its values in the Inspector.

**Controls** are in **Project Settings › Input Map** (`throttle`, `brake`, `steer_left`, `pop`,
`build_*` for the Workshop, ...), each with its keyboard keys and controller buttons.

## Reading the code

- **Every script starts with a `##` comment** saying what it is, how it fits in, and which other
  files it works with. Start there. Godot shows these in the editor's help (F1 / Ctrl+click).
- **Big scripts are split into sections** with `# ====` / `# ----` lines, listed in the header.
- **Nodes in `main.tscn` have a `setup()`** that `main.gd` calls at startup, in order.
- **The bike's physics tick** (`Bike._integrate_forces`) is a list of named steps: steering,
  wheels, landings, rider control, air control. The values a tick shares between steps are in
  the small `Tick` class at the top of that section; one tyre's contact is a `Contact`.
- **Input flows one way:** `main.gd` `_read_ride_input()` reads the Input Map actions and writes
  the bike's `in_*` fields; the bike never reads the keyboard itself (so tests can drive it).
- `##` comments on a constant or variable show up in the Inspector / help too; plain `#`
  comments are notes for whoever reads the code.


## Changing common things

| To change... | Look in |
|---|---|
| Controls | Project Settings › Input Map |
| Bike handling (suspension, grip, power, air control) | the "tuning" constants at the top of `src/bike/bike.gd`, grouped by suspension, tyres and steering, in the air, landings, pedalling, mass, manuals |
| Rider poses | `src/rider/body_poses.gd` (and the in-game pose editor, `src/garage/body_editor.gd`) |
| Maps and the default trail | `src/world/terrain/terrain.gd` (`STYLE_NAMES`, trail control points, ridge profile) |
| Weather presets and time of day | `src/world/weather/weather.gd` (`PRESETS`) |
| Graphics presets | `src/core/graphics.gd` (`PRESETS`) |
| Menu colours and fonts | `src/ui/ui_style.gd` |
| Default settings | `src/ui/hud.gd` (`settings`) |
| Outfit kits and bike paints | `src/garage/garage_look.gd` |
| Seed of the generated terrain | the **World Seed** property on the Main node |

## Running the tests

`autotest.gd` drives the bike through scripted rides (cruise, carve, pop, whips, wheelies,
drops, ...) and prints one line per ride: `PASS`, `FAIL`, or `INFO` (measured, no pass/fail).

```sh
./run_tests.sh                       # short core set, in a window, muted
./run_tests.sh build/shots --all     # every scenario
./run_tests.sh build/shots --only carve,pop --verbose
```

Or by hand (`--headless` skips the window; screenshots then don't work):

```sh
godot --headless --audio-driver Dummy --path . -- --autotest build/shots --all
```

`run_tests.sh` points the save folder at `build/test_userdata` so a test run never touches your
own settings and maps. Do the same (set `APPDATA` on Windows) when you run Godot by hand.

The air scenarios vary a little from run to run (Jolt physics with fast-forward), so compare
outcomes, not exact numbers. Other test flags: `--bench --terrain` (frame-time benchmark),
`--tour` (screenshot tour of riding and the Workshop), `--rider-shots` (rider close-ups). See the
top of `src/debug/autotest.gd`.

## Building and releasing

- **Web:** `./build_web.sh` exports to `build/web/` (`--serve` to try it locally).
- **Desktop:** `./deploy_desktop.sh beta|prod` exports the Windows build and uploads it as an
  auto-update. Installed desktop games check the **prod** channel, so only `prod` reaches players.
  It writes the build number into `src/core/build_info.gd` during the export.
- **Servers:** see `server/README.md`.

Player-facing changes are listed in `CHANGELOG.md`; model and sound credits in `CREDITS.md`.

## Tips

- Move or rename files from Godot's **FileSystem** dock, not your file manager, so references get
  updated. Keep each script's `.uid` file next to it.
- Scripts with a `class_name` (`Bike`, `Terrain`, `Hud`, ...) can be used by name anywhere; a few
  (`ride_audio.gd`, `ride_replay.gd`, `editor_*.gd`) are loaded with `preload(...)` instead.
