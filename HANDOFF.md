# Handoff: current state (2026-12-13, evening) - read this first

Written for two Claudes who have not been on the project for a while. Older notes are further
down (and in COLLAB.md); where they disagree with this section, this section wins.

## Desktop release 202612301733 · December 30, 2026
- Production Windows, Linux and Mac downloads went live by 17:37 UTC from vps-beta commit c5d0f08. The browser remains on 202612290115. Checksums of the browser HTML, JavaScript, WASM, PCK and shader list were unchanged.
- 57b2b10 contains the Workshop, tricks and motorbike work. 8abc85f integrates rider movement and clothing from the Windows-only 202612301617 build. Its original source had not been pushed. The recovered versions of nine scripts matched the live package's tokens and indentation when re-exported separately. The garment shader also matched.
- Older Linux builds and the first candidate crashed during renderer shutdown. c5d0f08 frees the cached bike scene templates in Main._exit_tree. The final Linux export passed six rendered scenarios and exited normally. There was a nonfatal shutdown warning for four audio objects using dummy audio. The Windows pack passed the same six scenarios under Godot on Linux. Windows and Mac native launches remain untested.
- Verified production archives against the local exports, public download endpoints and updater manifest. VPS had about 1.1 GiB free after upload. Check available space before the next deploy. Keep the web shader recording step for the next browser update.

## Deploy 2026-12-29 19:59 UTC: build 202612291959 on production (Windows, Linux, Mac; NOT web)
- From commit 7a6856a on vps-beta (pushed). Web stays on 202612290115 at the user's request: record the shader list again (tools/web_shaders.py) before the next web deploy.
- Built from a separate worktree, because the next update (MX race kit, circuit map) was already being edited in the main folder. Do the same when others have open claims.
- Not confirmed before the release (user: skip them): the pump track and loop bots in tools/home_yard_check.gd (5 bad on a busy computer) and
  tools/fakie_check.gd (it was run at the wrong frame rate: it needs --fixed-fps 120).

## Rewind, sit, manual gears (2026-12-29, Linux laptop), in the December 29 release

The user picked these three from the analysis of the Shuttlebums overlay clip, with manual gears as the default (whips: not picked, leave them).

- **scripts/rewind.gd** keeps 30 s of `Mark`s, one per replay frame (30 Hz, ~0.2 ms each): the replay's `Frame` for the looks, `Bike.keep_ride()`
  for the physics, the camera. It pauses the tree and moves the real bike, rider and camera (no copies). `Bike.ride_from()` puts the ride back.
  `keep_ride` takes every plain variable of Bike / RiderBody / PetrolEngine / Rider except `Bike.NOT_RIDE` (settings and set-up): **a new
  setting on Bike has to go in NOT_RIDE**, or a rewind puts its old value back; new riding state is picked up by itself.
  Rewinding voids a timed run (`Race.on_rewind`), drops an unbanked combo and starts a new replay clip. Not at home, in the tutorial, train runs or tests.
- **Gears**: `PetrolEngine.manual` / `change()`, `Bike.manual_gears`, setting `manual_gears` (true). Never in tests or for remote riders. Downshifts that would
  over-rev are refused; pulling away in a high gear bogs (`BOG`). Touch controls have no gear buttons, so they stay automatic.
- **Sit**: `Bike.in_sit` / `sit`, consts `SIT_*`; the pose is in `_rider_motion`. On a controller it shares RB with trick 2: on the ground it sits, and
  a press during a short hop (< 0.6 s to the ground) or held over a lip starts no trick (`sit_button`, `_trick_step`).
- **Buttons**: shifting is on the press, so D-pad up / down can't also be holds. Tap D-pad left = camera, hold = rewind (`main._hold_buttons`); hold Reset = start flags.
- Rewind's drawing: `_show()` places the bike by the model's and rider's own places as they were at `open()` (`_model_at`, `_rider_at`) and `_end()` puts
  them back. Reading `_v10.transform` back every frame added up and left the rider up to 99 m behind for good (fixed 2026-12-29). Marks from before a view
  change are shown in the present view (`_one_view`). Check: `tools/rewind_look_check.gd` and the same with `-- --views`.
- Checks: `tools/gears_check.gd`, `tools/rewind_check.gd` (they press real pad buttons, `tools/ride_check_base.gd`), `tools/mx_corner_check.gd -- --sit`.

## Ten Stitches (2026-12-29, Linux laptop), in the December 29 release
The built-in double black trail, a project on the Forest world (template "stitches"; nobody's Forest map is touched).
- scripts/ten_stitches.gd loads assets/maps/ten_stitches.bin (ground, 25 cm detail, rocks, trees, timed trail);
  scripts/ten_stitches_signs.gd builds the gate, posts, arrows and finish. Built by tools/ten_stitches (README there).
- Its trail record is `built_in`: always read from the file, the Select tool can't pick it, Race draws no arches on it.
- Why its own map: Virgin Ridges has the height but is bare desert, Forest has the woods and lake but only 61 m of drop.
- Laptop preset, HD 620, 1366x768: 57-58 FPS down the whole trail, stock Forest 58 with the same tool. What made the
  difference was the scatter on the hillside, not the trail's rocks: TrailEdges lays no gravel, boulders or logs of its
  own on this map, ForestCover draws part of the plants past 16 m on the Laptop preset (this map only).
- Times are local only: the server's boards know shared maps ("map-<id>"), not this one.
- Rebuilt the same day after the user rode it ("more curvy and uphill instead of steep and downhill techy", "the bike just
  loses all handling" in the rocks). Was 1435 m / 183 m / a fifth of it climbing; now 1318 m / 326 m, always down, less than
  half the turning. What went wrong, so it isn't repeated: the test rider had speed limits in the rocks and saw every step
  coming. `ride.gd --human` has neither; it fell about 20 times a run on the first version and under once a run on this one.
  Rules that came out of it: no crest right before a bend; nothing over 2-3 cm proud on the ridden line (check.py lists every
  curb over 5 cm within 45 cm of it), the big stuff beside it and on the harder lines.

## The project in one paragraph
"Loam" (repo name shuttlebumsremake): a downhill / freeride mountain-bike game in Godot 4.7.2
(GDScript, Jolt physics). Desktop (Windows, Forward+) and web (Compatibility renderer) builds, an
online multiplayer server, a Trail Workshop map editor, community maps, a Garage for the rider's
look, and a replay editor that exports photos and videos. The user has the original inspiration
game's developer's permission to copy it 1:1. The V10 model's brand logos were replaced with "SANTAS SHOES" on 2026-12-13 for trademark reasons (tools/rebrand_v10.*); keep the model's CC-BY credit in CREDITS.md.

## Laptop performance pass (2026-12-20, Linux laptop, HD 620), committed on vps-beta ("Virgin Ridges map, ..."), not deployed
- Measured with --bench (1366x768, Medium, Realistic). Forward+ GPU ms on Green Hills: 27.5 with MSAA 2x,
  23.3 SMAA, 22.8 FXAA, 21.5 no AA. Mobile renderer 14.5 (FXAA), Compatibility 11.5. Forest: Forward+ 32,
  Mobile 25 (FXAA); Mobile+SMAA 26.4. Bike+rider ~6 ms (rider Body 28k tris, no LODs; its shadows only
  ~0.8 ms). Terrain shader vs plain material ~5 ms.
- Medium preset AA: MSAA 2x -> SMAA (Graphics.AA_SMAA); hud._load moves saved untouched Medium (aa 1) to
  SMAA once (key gfx_med2).
- New Graphics > Renderer: Full (Forward+) / Fast (Mobile). The choice is user://renderer.cfg, which
  project.godot reads as application/config/project_settings_override. Graphics.renderer_boot (main._ready,
  only with no user args): no file yet + integrated GPU -> writes Fast and restarts the game once.
  NOTE for benches on this laptop: once the real game has run, user://renderer.cfg says mobile, so
  windowed benches use Mobile unless you pass --rendering-method forward_plus.
- main._bench_toggle: new --bench-off bike_shadow.
- Next ideas: rider Body LODs, Forest triangle count (690-900k drawn), terrain shader cheap path.

## Whip air pose fix (2026-12-20, Linux laptop), committed on vps-beta ("Virgin Ridges map, ..."), not deployed

The rider curled into a ball in whips (legs at ~67 % of full length, chest folded about 70° onto the laid-over bike, shoulders rolled 47° onto the bike after letting go). The reference clips keep the rider up over the bike, with long legs pushing it out. Changes:
- `body_poses.gd` whip_left/right: hang flipped to the HIGH side (±0.12), lower 0.29 → 0.06, chest -29 → -8. With hang 0.20 the hips pulled a held-whip landing back upright under Body movement beta.
- `rider_body.gd` `step`: a bike laid on its side (nose near level) no longer counts as a "big rotation" the body must follow.
- `rider_body.gd` `pose_relative`: in a whip the natural pitch fades out by `roll_w`, because the yaw toward the direction of travel came out as a bend about the bike's cross axis.
- Result: legs reach 0.71–0.90, shoulders stay within about 25° of level, both modes. Suites: all pass except `school_text`, which fails with or without this change. Under LOAM_DRIVE=1, `angled_rough_weave` and `flip_wound` fail before this change too. `whip_held_landing` is flaky under LOAM_DRIVE=1: HEAD passes 3/5, this change 4/5.
- Default turndowns (user: "turndowns should still be doable by default"):
  - `Bike._turndown_ask()` drives both turndown checks. With Steer turndowns off, a controller (`hard_turndowns`, set each frame from `Pad.using_pad` in main) turns down only once the steer stick is pushed to its edge the same way as the whip (`TD_HARD_FROM` 0.88 to `TD_HARD_FULL` 0.98). Less steer is the normal whip.
  - Keyboard: unchanged, because a steer key is always full.
  - Also: `stick_intent.gd` (no lip halving when pushed that hard), the Trick School turndown lesson (doable on a controller without the setting), the `school_text` expectations, and the setting's tooltip.
  - Checked in a scratch copy: with the stick at the edge it matches `td_simple` / `td_beta` exactly; at 0.8 it stays a whip.
- Half shell removed from the Garage (user 2026-12-20):
  - `GarageLook.HELMETS` is now Full face / Beanie / Beanie with pom-pom, and `HELMET_IDS` [0, 2, 3] keeps the saved / network numbers.
  - `geometry_style` and `get_look` turn an old "helmet": 1 into 0, so old saves and other riders get the full face.
  - The 6 kits that had it are now full face in their old helmet colours.
  - The built half shell in `rider_skin.gd` stays only as the fallback when helmet.glb fails to load.
- Badlands look, from the user's desert clip (~/Videos/desertthing.mp4):
  - weather.gd: a deeper blue sky with a bluer horizon and haze; fog starts at 0.55 x view instead of 0.4 x; shade 0.22 on every renderer but Compatibility (Mobile wrongly had the web's flat 0.75).
  - terrain_ground.gdshader, `clay_ground` only: paler cream base, less and paler (ochre) rust, blue-grey water stains down steep faces, more cracked mud, and a grey-brown gritty ridden line with stones.
  - graphics.gd `_apply_style`: Realistic gets the Forward+ grade on Mobile too. It had the Compatibility "soft" grade (saturation 0.9), which washed out every map on laptops.
  - Shots compared on Mobile and Forward+.
  - Not done yet: denser shrub scatter, distant cliff backdrop (on Medium view the ring's ranges are past the far plane, so the horizon is a haze band), wide action-cam FOV.
- Straight air is NOT changed. There the pelvis still drops (legs ~0.7) from `_bb_off` y -0.21 in the air (BB_SLACK plus the beta "knees up" -0.09).

## Virgin Ridges map (2026-12-20, Linux laptop), committed on vps-beta ("Virgin Ridges map, ..."), not deployed
- The user asked for the Red Bull Rampage scan in ~/Downloads. Its licence is CC BY-NC-SA and the game takes donations, so the user chose "recreate it as close as possible", named "Virgin Ridges (Recommended)".
  - NOT used: the scan itself (~/Videos/rampage.glb and ~/dirty/assets/park/rampage), in any form. No Red Bull name anywhere in the game.
- Ground: real heights from USGS 3DEP (US public domain).
  - Near file: 512 m square at 1 m, UTM 12N, centred at 307340 E, 4115740 N. That is the ridges round the mapped start gates south of Virgin, Utah.
  - Far file: 3.6 km square at 8 m, used by the vista ring.
  - Files: `assets/maps/virgin_ridges.bin` and `virgin_ridges_far.bin`.
  - `tools/make_virgin_ridges.py` rebuilds both byte for byte, using numpy only.
  - Credited in CREDITS.md (Map data) and credits.gd.
- How it fits in: it's a Workshop project template (`"virgin"`) on the Badlands world, so it has the Badlands clay, mood and saves, and no new Style. (The save's style field is 2 bits and all 4 values are taken.)
  - terrain.gd: `template_ground("virgin")` reads the file. `VIRGIN_HOME` is the start on the ridge top (-230, 56), facing east down the fall line. `is_virgin()` / `virgin_far()` give `far_height`, and map_scenery's `_ring_height` uses the real ground as is.
  - projects.gd: `open_virgin()` makes the project the first time, then reopens it. `leave_virgin()` and `on_virgin()` are the other two.
  - The main menu's Change map has a VIRGIN RIDGES (RECOMMENDED) row. On it, BADLANDS goes back to your other Badlands project. The Workshop's new-project dialog offers the template on Badlands. The loading screen and `map_title()` say "Virgin Ridges".
- Tested:
  - Loading-shots tour on Mobile: the rider drops the real ridge, and the far ring shows the real cliffs.
  - Menu flow switches in and out, and reopening reuses the same project.
  - Full suite 92/95. The failures are bowl_carve (intermittent), rut_skid (the other session's new test) and school_backflip (bike.gd was being edited during the run).
- Not done: no trail is cut; it's freeride on the raw ground.

## Tutorial redo (2026-12-20, Linux laptop), NOT committed (waiting on the user)
- The user asked for a complete redo: ask on the first launch, match the default settings, cover everything, on a
  custom course where every jump is right. Trick school (`trick_school.gd`) is gone; the details are under
  **Tutorial** in "Latest" below.
- Game changes it needed:
  - `progress.gd` scrub: tuck held up the lip until the wheels leave also counts (`_absorbed`). With body drive the
    bike leaves at the angle it climbs, so the angle test alone (`SCRUB_LOW`) almost never passed.
  - `trail_rocks.gd`: no ridge rock gardens on the tutorial course. (Every Green Hills template project, flat
    ones too, still gets them at the ridge spot: `_ridge_line()` doesn't check `_has_ridge`. Not changed.)
- **Known bug, not fixed (bike.gd / terrain collision):** a wheel ray going straight down onto an exact vertex of
  the 1 m ground grid (a lane at an integer x) can miss the ground for one tick. The suspension drops out, the bike
  gets kicked (about -3 rad/s pitch) and its speed changes by up to ~5 km/h. It happens anywhere in the game, not
  just on the course. The course lanes are moved off the grid lines to avoid it.
- Checks run:
  - TutorialBot: 30/30 on the keyboard and 30/30 on the controller first-launch setups.
  - The bot also rode part of the tutorial in a real window, taking screenshots.
  - `--all` suite: 93/95. The two failures failed before this too: `tutorial_backflip` (was `school_backflip`; it
    passes on its own) and `bowl_carve`.

## Virgin Ridges polish, far backdrop, desert scrub, straight-air pose (2026-12-20), NOT committed (done, waiting on the user)
- Virgin Ridges:
  - `Terrain.VIRGIN_STARTS`: 4 start flags on other ridge tops. A search over the heights picked them: a gentle roll-in, then 25-36 m of drop over 70 m without climbing.
  - At load, a Virgin map with no `spawns` / `home` key gets them. So does one after a Workshop reset, which keeps only the template.
  - Junipers only on slopes under 0.3, at about a quarter of the density and 0.65x the size.
  - `Weather.clear_air` (set in main.gd) starts the fog at 0.72 x view instead of 0.55.
- Far backdrop (Badlands world, Virgin included):
  - `far_backdrop.gdshader`, plus `MapScenery._backdrop_mesh` / `_update_backdrop`.
  - The ring's grid, the map square included, at 16 m, drawn again. Each vertex keeps its direction from the camera and is pulled in to view-12..view-2 m. It has no depth fog; it fades into the fog colour itself.
  - `view` = cam.far - 60. That's Graphics' far = view + 60, so a camera with a different far (Build 4000) shows nothing new.
  - Weather fog pulls `fog_depth_end` in, and the backdrop then goes to full haze.
  - Badlands ring gully noise is 0.07 instead of 0.25. The old value was finer than the 16 m grid and made spikes, which the backdrop showed.
- Desert scrub: a "sage" kind (2-3 low grey-green blobs), drawn in the shrubs layer (75 m, no collision, no shadow).
  - Step 3.6 m, patchy. Badlands slopes up to 0.75; Virgin up to 0.55, sparser.
  - Badlands junipers 0.6 to 0.8 density.
- Straight air (beta body only, `Bike._body_beta_offset`):
  - Hips about 5 cm under full stretch in the air (was 21 cm down: slack + 0.09 knees up).
  - Landing soon: full stretch + 0.01, so there's travel to soak the landing.
  - Lip stand-up unchanged.
- Tested:
  - Shots on Mobile, Badlands and Virgin: the backdrop shows hazy ranges, and the real mesa and cliffs on Virgin.
  - Virgin start wheel: 5 starts.
  - Suites: normal 92/95 (school_backflip, bowl_carve, rut_skid: same as before). Beta 91/95.
  - Beta reruns, 3 of 3: flip_front and whip_held_landing PASS with the new air pose; flip_wound FAILs with the old pose too.
- Straight air checked by eye: drop_7_flat with LOAM_DRIVE=1, side shot at 0.5 s of air. `_bb_off.y` is -0.01 (it was -0.15 at that moment): standing tall over the bike instead of crouched.
- The other session's uncommitted work is in the tree too: carve_ruts / tire_tracks deleted, rider.gd RIDER_DBG, and the bike.gd turndown rework.
- Loading pictures (2026-12-20): `assets/loading/<key>.jpg` + `<key>_2.jpg` (keys: the style keys and `virgin`), 1920x1080, imported as lossy WebP (0.85; lossless was ~620 KB each in the pck). Made with `-- --autotest <dir> --tour --terrain --loading-shots --tag <x> --preset 3 --weather partly_cloudy --time 15` and `--rendering-method forward_plus`, in a fresh `XDG_DATA_HOME` switched to the map first (`Terrain.switch_style` / `Projects.open_virgin` from a `--script`). The tool stops time on the ground and near the top of a pop + whip and draws 7 angles into a 2880x1620 SubViewport; it turns the skin's subsurface scattering off for them (offscreen it breaks into blue blocks on a forearm against the distance; the game window is fine). `loading_screen.gd` crossfades the two (7 s each) with a slow push-in, TAGLINES under the name.
- Pause menu / Settings simplified (2026-12-20): the pause menu is five rows at most (user): Ride, House, Settings, Replay editor, Trail map (`hud.gd _build_menu`); on the tutorial course Tutorial replaces Trail map. Restart run, Race, Train, Trail Workshop, Main menu and Quit left it: reset key, start wheel (roller line), house computer (Builder, Community, Multiplayer), Esc in the house = main menu. Train has no other way in yet. Settings tabs fold their rarer rows with `_more(page)` (returns a hidden box; a "More options" Show / Hide row). The settings list shows 6 rows at 768 px.
- Testing note: the default `--tour` ends with `clear_saved_edits()`, which blanks the live save (a Virgin project included). Use `--loading-shots`, with a camera that copies the game camera's `far`, or the backdrop won't show.

## Deploy 2026-12-20 22:28 UTC: build 202612202228 on production (Windows, Linux, Mac, web)
- From commit ca4eacc on vps-beta (pushed): CHANGELOG "December 20, late: whip start". Download page updated.
- Checked: version.json with exe_sha256; /, download/, spotify-connect/, status/ and the three downloads return 200.

## Whip start look (2026-12-20 late, Linux laptop), the "December 20, late" release
- `bike.gd WHIP_START_*`: drawn-only envelope `_ws` (0..1) for the first ~0.5 s of a right-stick push (`_ws_t`, `_ws_side`): hips up and back over the bike, chest rolls away and turns with the bars, drawn bars lead (`_vis_bars_add`, used by both the rider and the bike's drawn fork), the pulling elbow goes out, and in the air the cranks turn +35 deg so the back pedal drops. The hips are mostly pinned by reach (front leg straight, arms on the grips), so the cranks are what lengthens the back leg.
- If the rider pedals into the lip the cranks are still spinning at take-off and the crank part barely shows (the loading-shots tool pedals in). Possible next step: level the cranks as the wheels leave.
- `main.gd WHIP_STICK_CURVE` 1.6 (2.0 was a bit soft).
- Before / after pictures: `--loading-shots --whip 1 --air <t>`; headless runs need the shots skipped (scratch patch), or the tool errors at save_png.

## Deploy 2026-12-20 18:49 UTC: build 202612201849 on production (Windows, Linux, Mac; web 202612201853)
- From commit 8b8570c on vps-beta (pushed): CHANGELOG "December 20, evening: controller feel". Download page updated.
- Checked: version.json 202612201849 with exe_sha256; /, download/ (Dec 20 evening entry), spotify-connect/, status/ and the three downloads return 200.

## Controller feel (2026-12-20 evening, Linux laptop), the "December 20, evening" release
- Right stick whips: `main.gd WHIP_STICK_CURVE` (2.0) squares whip_q / whip_e strength unless the last whip input was a key.
- Left stick steering: `main.gd STICK_STEER_BOOST` (1.0, was 0.5) in `ground_stick`.
- The rider shows the right stick: `bike.gd STICK_HIPS_VIS` / `STICK_LEAN_VIS`, added to the drawn body in `_apply_body_to_rider` after the physics (nothing physical reads `rider.body_offset` / `body_basis`; checked by A/B: riding results identical).
- TutorialBot: the BERM step is flaky on keyboard AND controller, in the 17:58 build too (2 of 4 keyboard runs gave up on both builds); the rest passes. Worth a look at the berm or the bot's berm line.
- The bot sets the controller preset in settings.cfg when it rides `--ride pad`; restore the scratch settings before running keyboard tests or they fail for the wrong reason.

## Deploy 2026-12-20 17:58 UTC: build 202612201758 on production (Windows, Linux, Mac, web)
- From commit 119f2d6 on vps-beta (pushed), everything in CHANGELOG "Not released yet" as of then: tutorial
  course, Virgin polish, far backdrop, loading pictures, pause / settings simplification, body movement stance +
  tech pass, knees / elbows out fix, flick to hop, no crash bang, hub heard as from the helmet.
- Checked: version.json 202612201758 with exe_sha256; /, download/ (Dec 20 entry), spotify-connect/ and the three
  downloads return 200. Zip / tar contents not re-downloaded.
- Known: the bike loops over backwards when the front tyre hits a rock face taller than the axle (old too).

## Deploy 2026-12-20 00:45 UTC: build 202612200045 on production (web same time)
- Windows, Linux, Mac and web, from the UNCOMMITTED working tree on vps-beta (on top of 7116f6d). Contents:
  CHANGELOG "December 19, night": both tyres remember their load (fixes "more slippery"), wheelie
  rework, pedal cadence, hips show steering, head-over-bars guard, beta stance retune.
- HELD BACK (not deployed, not in the tree): unfinished wallride work (pre-lean feelers, curved
  foot on the deck, steering along the wall, standing the bike up off it; part from another
  session). Saved in /home/dev/loam-wip-wallride-20261219/ (full files + all_uncommitted.patch).
- 18:14 UTC deploy (202612191814, commit 7116f6d) went out before this; its notes are CHANGELOG
  "December 19, evening".

## Deploy 2026-12-19 15:47 UTC: build 202612191547 on production (web 202612191550)
- Windows, Linux, Mac and web, from commit 05c32c2 (vps-beta, NOT pushed). Contents: CHANGELOG "Not released yet"
  (the Trail Builder update). The community server was NOT updated: description / difficulty / remix credit and
  per-trail leaderboards need server/share_server.py deployed (user's OK first).

## Workshop "Trail Builder" update, Stages 1-4 (2026-12-19, Linux laptop, commit 05c32c2)
Player-facing list: CHANGELOG "Not released yet". Code map:
- Stage 1: smooth builds (Terrain SMOOTH, _cell_grid, fine meshes in 16 m pieces), 100 diff-undo steps,
  snapshots (Terrain.take_snapshot...), projects (scripts/projects.gd), MAP ▾ menu, tool search,
  Select tool (scripts/editor_select.gd, Tool.SELECT, key V; areas capture height/dirt deltas against
  _original_heights + records + smooth marks; saved builds in user://builds/*.build, share codes
  "LOAMBUILD1:" = zstd var_to_bytes with heights quantized), Workshop tutorial (workshop_tutorial.gd,
  user://workshop_tutorial.cfg; offered on first visit, MAP ▾ > Tutorial).
- Stage 2: trail records (scripts/trail_records.gd, editor_data["trails"] id -> {name, diff, timed, points,
  settings, sections, line, idx/before/after}). The Trail tool's build is captured (Terrain.capture) so a
  trail can be taken out (before + changes made on top since) and relaid; jump records near it are lifted
  and put back. Per-section width/berm/rollers/surface (build_corridor `per` arrays). Signs + finish posts
  (editor_features _trail_sign). Race: `choice` picks the track ("" = race gates, else a trail id;
  track ids "<map id>-t-<trail id>"), riding through a timed trail's start in free ride starts an `auto`
  run. Trail map: scripts/trail_map.gd (pause > Trail map, house computer "trails" app).
- Stage 3: Gap jump shapes (gap_shape: tabletop / step-up / step-down / road gap), jump helper (fit_speed
  -> _fit_knuckle), North Shore styles 3 skinny / 4 drop deck / 5 teeter (object kind "teeter",
  TeeterBody), Rock garden tool (Tool.ROCKS, object kind "garden"), Naturalize brush (Tool.NATURE,
  one "scatter" object per map).
- Stage 4: server/share_server.py: items get description / difficulty / remix_of / remix_name /
  remix_author (columns added on start), track_item accepts map-<id>-t-<trail>. Client: share form
  description + difficulty, Remix button (download as a project, open the Workshop; Projects "origin"
  field -> remix_of on share). THE SERVER CHANGE IS NOT ON THE VPS: needs the user's OK to deploy.
- Tests in the session scratchpad (sel.gd, st3.gd, undo.gd, look2.gd); regression set unchanged.

## Deploy 2026-12-19 05:44 UTC (Linux laptop): build 202612190544 is on production (web 202612190548)
- Live for Windows, Linux, Mac and web from UNCOMMITTED laptop code (vps-beta at 562c885 + working tree):
  commit and push it. Contents in CHANGELOG.md, December 19.
- Community server updated 05:49 UTC: prod `mtbshare` runs server/share_server.py from this tree (movesets,
  account sync /api/me/sync, map-download XP; new tables map_downloads/saves made on start). Backups in
  /opt/mtbshare: share_server.py.bak-202612190549 and share.db.bak-202612190549. Beta `mtbshare-beta` not updated.
- Danfeng Mountain (built-in scan map) shipped in this build, then removed at the user's request (not released
  yet). The loader support stays: CustomMap.BUILT_IN (empty), res:// folders, terrain.stock fill;
  tools/convert_scan_map.py makes one from a scan .glb.
- Trick school: Tabletop and Turndown lessons removed (their detection broke with the corner changes).
- Levels unlock nothing (Progress.UNLOCKS empty); curve x1.5 past level 10, old saves keep their level
  (progress.cfg rider/curve_base). Lean pumping (bike.lean_pump, setting lean_pump, off). Name tags depth tested.
- A spawn-pad test that's first in an --only list doesn't run (runner quits); put cruise first.
- Still waiting for the user's OK: custom map upload (TS Trails, Broad Street), download page.

## Deploy 2026-12-19 04:16 UTC (Linux laptop): build 202612190416 is on production (web 202612190421)
- Live for Windows, Linux, Mac and web, built from vps-beta 562c885 plus uncommitted laptop work (commit it
  before the next deploy from anywhere, or it is lost). Contents in CHANGELOG.md, "December 18, night":
  laptop performance (integrated GPUs start on Medium, Forest pine shadows from 48-tri stand-ins, 2048 shadow
  map on integrated GPUs, dynamic resolution + FSR 1 below 100 %), Realistic spins (setting `real_spins`, on),
  front tyre grip memory (FRONT_GRIP_MEMORY), damper sideways part measured on the smoothed slope
  (lean_normal), head lead fixed (head_lead(), + = left; carve poses' head_turn signs flipped).
- New tests: angled_rough(_fast/_lean/_lean_l/_weave), real_spin_takeoff/_reverse/_late, old_spin_reverse,
  carve_brake; test lines print front_slip=%.
- Download page NOT updated (still at December 15): waiting for the user's OK.
- Still open: CPU stutter while riding (1 % low ~10-13 fps in the Forest on an HD 620; not shader compiles).

## Deploy 2026-12-17 13:31 UTC: build 202612171331 is on production (web 202612171330)
- Live for Windows, Linux, Mac and web from commit b387a01 (pushed to vps-beta). Contents in CHANGELOG.md, December 17.
- Waiting for the user's OK: community server update (moveset sharing, account saves), custom map upload, download page.
- After changing a shader or Godot, remake web/shader_bank.json with tools/web_shaders.py (any run of it starts recording).

## Deploy 2026-12-14 04:29 UTC (Windows session): build 202612140429 is on production
- Live for Windows, Linux, Mac and web; site pages 200, version.json + exe_sha256, zip / tar contents and Mac
  testzip checked. Contents in CHANGELOG.md (Grip assist, Combos & run score, riding settings, Sim tweak,
  Real life round 2). Not pushed to GitHub.
- Built from a clean worktree of commit 63adc69 so another session's unfinished **Urban spot** (uncommitted in
  the vps-beta worktree: urban_spot.gd, urban_editor.gd, urban_shots.gd + hooks in main.gd / hud.gd /
  main_menu.gd) did **not** ship.

## Deploy 2026-12-14 03:07 UTC (Windows session): build 202612140307 is on production (+ Tweaks; 0228 earlier)

- It is live for Windows, Linux, Mac and web; the checks above passed. It ships Real life graphics, 3D grass, Ultra
  speed-ups and replay keyframes on the timeline (see CHANGELOG.md). Not pushed to GitHub.
- The Windows PC now has the Linux and macOS 4.7.2 export templates, so `deploy_linux.py` and `deploy_mac.py`
  work here. Set `GODOT=<console exe>` and `VPS_DETAILS=C:/Users/dev/shuttlebumsremake/vpsdetails.txt`.
- The downloads roughly doubled in size (Windows zip 104 MB, Linux 95 MB, Mac 104 MB) because of
  `assets/realworld/`. The web build excludes that folder (21.5 MB pck).

## Latest (2026-12-13, Linux laptop session): read this before anything else
Production is on **build 202612132031** for Windows, Linux, Mac and web. Everything is committed and pushed
on `vps-beta`: run `git pull` on the other computer before working. Player-facing contents are in CHANGELOG.md
(builds 202612131652, 202612131716 and 202612131826) and on the download page.

What changed today, newest last:
- **Trick detection** (`scripts/progress.gd`; no trick buttons, everything comes from what the bike does):
  - Laid-over tricks are named by where the nose points at the deepest lay-over (`yaw_off` against the roll):
    - nearly straight (< 22°) is a **TABLETOP**;
    - turned with the lay-over is a **TURNDOWN**;
    - turned against it is a **WHIP**.
  - **SCRUB**: a lip of 10°+, leaving it laid over 25°+, and launching at most 0.6× the lip's angle.
  - **MANUAL / WHEELIE / NOSE MANUAL**: on one wheel for 0.8 s+, paid per metre.
  - **LATE was removed** at the user's request.
  - Thresholds are first guesses. Scrubs and manuals were only tested with made-up inputs, not on real jumps.
- **Steer turndowns** (Settings > Controls, `steer_turndowns`, off by default): in `bike.gd _air_control`, front
  whip + hard steer the same way blends the yaw goal to a turndown. It's for players who use sticks only.
- **Replay**:
  - a 4:3 picture shape;
  - the render process (`main._render_replay`) now hides every CanvasLayer outside the replay each frame, so
    game UI stays out of videos;
  - **other riders are recorded** (`RideReplay._record_others`: up to 4 within 150 m, from `net.players` buffers;
    `Frame.others`, `Run.looks`; packed as frame index 17 and run "looks", so old clips still load) and played
    back as `RemoteRider`s with no name tags. Uploaded kit art isn't saved in clips.
  - Idea not done: let the cameras follow another rider.
- **Landing bounce fix** (`bike.gd`):
  - Cause: the suspension rebound damping was too light, so landings sprang the bike back into the air.
  - Fix: for `LAND_SOAK_TIME` 0.5 s after a landing from 0.25 s+ of air, rebound damping is up to
    `LAND_SOAK_REB` 2.5×.
- **Tutorial** (`scripts/tutorial.gd` Tutorial, `scripts/tutorial_course.gd` TutorialCourse; replaced Trick school):
  - The course is a project on Green Hills made from the `tutorial` template (`Projects.open_tutorial()` /
    `leave_tutorial()`, which remembers and restores the map you were on). `Terrain.template_ground("tutorial")` is
    `TutorialCourse.ground()`; its start flags and home are rewritten from TutorialCourse on every load.
  - One lane per part, all running north (`LANES`). Each part starts at a set place and speed (`STARTS`).
    `Tutorial._place` holds the bike there for a count, then lets it go at that speed.
  - Jumps are specified by lip angle and height, the airtime they're for and a measured takeoff. `design()` flies
    that takeoff (`Bike.air_gravity`) and lays the landing under it:
    - one straight slope (the chord, kept under the flight and clear of the rear wheel) through the sweet spot;
    - then a run-out circle.

    **Never make a landing steeper below its sweet spot:** the bend kicks a fast bike back into the air.
  - Takeoffs depend on the bike's physics. After changing the lip, the suspension or the pop, re-measure the
    takeoff and the start speed, then run the bot. The bike leaves 6-12° flatter than the lip, and less flat on
    steep lips.
  - Lanes sit off the 1 m grid lines: a wheel ray straight down onto a vertex of the ground's collision can miss
    for a tick, and that kicks the bike (see the tutorial section at the top).
  - Steps (`Tutorial.steps()`): `[id, chapter, title, goal, lane, check]`. How each one is judged is in
    `_watch` / `_watch_attempt` / `_judge_jump` (tricks by `Progress.trick_landed` names). The how-to text is
    built from the player's bindings and settings (`how_text`).
  - Done steps are saved in `progress.cfg` `rider/school` as `"t:" + id`. Old Trick school ids are left alone.
  - Where players find it:
    - the first launch asks after Keyboard / Controller (`hud._ask_tutorial`);
    - main menu > TUTORIAL;
    - Pause > Tutorial (chapters, skip a step, leave the course).
  - **TutorialBot** (`scripts/tutorial_bot.gd`): rides every step through real input events with a first-launch
    preset.
    - Command: `-- --tutorial-check <dir> --ride kb|pad [--fast] [--only a,b] [--trace id] [--profile lane]
      [--takeoff]`. Delete settings.cfg first so it's a new player. With `--fast` the physics runs 4× faster
      (same 1/120 s ticks).
    - Last run: 30/30 on the keyboard and 30/30 on the controller (some steps took 2 goes).
    - The controller turndown reads the right stick's raw position (`Input.get_joy_axis`), which events can't
      move, so the bot hands `td_stick` to the bike after main has read the controls.
- **Remote notice** (`scripts/remote_notice.gd`, added in `main.gd` next to Updater; all platforms):
  - The game reads `<server>/desktop/notice.json` at start and every 30 min. Fields: `{"id", "message", "url",
    "ended"}`.
  - With a message: a banner with OK / Open.
  - With `"ended": true`: a full-screen wall that pauses the game; it's cached so it still shows offline.
  - A 404 turns it off. There is no notice.json on the server, so it's off.
  - Leave it out of CHANGELOG.md, the download page and in-game text. Only upload notice.json when the user
    asks.
  - Mac / Linux builds have no auto-updater, so they only get changes by re-downloading. Auto-update for them is a
    suggested next step.

Linux laptop setup:
- The project is at `/home/dev/shuttlebumsremake`. Godot is `~/.local/bin/godot`.
- Beep: `sh ~/.claude/beep.sh`.
- The deploy venv with paramiko is `~/.cache/loam-deploy-venv`. Run each deploy as
  `GODOT=~/.local/bin/godot VPS_DETAILS=$PWD/vpsdetails.txt ~/.cache/loam-deploy-venv/bin/python <script>`.
- Deploy order: `deploy_desktop_fast.py prod`, `deploy_linux.py prod`, `deploy_mac.py prod --page`,
  `deploy_web_fast.py`.
- After a deploy, check:
  - `desktop/version.json` has the new version and an `exe_sha256`;
  - `loam-prod.zip` holds only `Loam/loam.exe`;
  - the Linux tar holds only `Loam/loam.x86_64`;
  - the Mac zip passes testzip;
  - `/`, `download/` and `spotify-connect/` return 200.

Open threads:
- Tune scrubs and manuals on real Ridgelands jumps.
- Add tests for trick naming and the landing bounce.
- Lobby admin kick / ban / mute. Also, how hard Steam lobbies would be.
- Rerun `tools/stats_report.py 7` in a few days.
- Spotify 403: most likely the account isn't under User Management.

## Where things are
| Worktree | Branch | What |
|---|---|---|
| `C:/Users/dev/shuttlebumsremake-beta` | `vps-beta` | **The live game. Work here.** Everything deployed comes from here. |
| `C:/Users/dev/shuttlebumsremake` | `green-hills-rider-menu` | Older main checkout. Shell sessions start here, so always `cd` into -beta. |
| `C:/Users/dev/shuttlebumsremake-organize` | `organize-project` | An unfinished move of files into `src/` and `docs/` from an old commit. Pushed as WIP only. Do not merge without asking the user. |

`main` on GitHub is far behind `vps-beta`. Nobody has merged `vps-beta` into `main`. Ask the user before doing so.

## House rules (from the user, all still in force)
- **Beep** before any question, confirmation, or point where the user is needed, and at milestones:
  `powershell -NoProfile -ExecutionPolicy Bypass -File "C:/Users/dev/AppData/Local/Temp/claude/s/823151877759/scratchpad/beep.ps1"`
  (if the scratchpad is gone, `[console]::beep(880,300)` does the same).
- **Mute test runs**: pass `--audio-driver Dummy` to every Godot test or screenshot run. Windowed runs: `--position 40,40`.
  Test runs use a scratch `APPDATA=...` folder, deleted afterwards. **Exports** use the real %APPDATA%,
  because the export templates live there.
- **Commit** with explicit `git add <paths>` after `git status`. Never commit vpsdetails.txt, .env or similar files.
- **Push, deploy, and production server changes need the user's explicit OK**, each time.
- **VPS credentials**: only read inside scripts from the gitignored `C:/Users/dev/shuttlebumsremake/vpsdetails.txt`.
  Never print them. Write the host as `<vps>`. Never put GitHub credentials on the VPS.
- When asking for approval, end the message with the question in its own paragraph, naming the action and the target.
- Use they/them for anyone whose pronouns aren't given. Stop only the processes you started.
- Two Claudes in one worktree: log claims and progress in **COLLAB.md** before touching shared files
  (`hud.gd`, `main.gd`, `bike.gd`, `ride_replay.gd` are the hot ones). `ListAgents` / `SendMessage` work
  when both sessions are on this machine. Otherwise COLLAB.md is the channel.

## Commands
```sh
GD=/c/Users/dev/Downloads/Godot_v4.7.2-stable_win64.exe/Godot_v4.7.2-stable_win64_console.exe
cd /c/Users/dev/shuttlebumsremake-beta
# parse check one script
"$GD" --path . --headless --audio-driver Dummy --check-only --script scripts/X.gd
# physics suite: 9 core scenarios, or --all (22); --only a,b picks some
APPDATA=$TMP/appdataT sh run_tests.sh $TMP/shots --audio-driver Dummy --headless [--all]
#   expected: everything PASS except shlarp_flat (fails since before Dec 12, known)
# screenshot / driver scripts: extends SceneTree, instantiate main.tscn, drive m.hud / m.replay, save PNGs
"$GD" --path . --audio-driver Dummy --resolution 1280x720 --position 40,40 --script my_shot.gd
# deploys (need the user's OK): desktop ~35 s, web ~35 s
python deploy_desktop_fast.py prod      # or beta. Every installed desktop game checks PROD only.
python deploy_web_fast.py               # live web site; old site kept at /srv/mtb/web.prev
python deploy_linux.py prod --page      # native Linux download (desktop/loam-linux.tar.gz, same
                                        # version as the Windows build) + uploads the download page
python deploy_mac.py prod --page        # macOS download (desktop/loam-mac.zip): universal Loam.app,
                                        # ad-hoc signed from Linux, not notarized (players right-click > Open
                                        # the first time); same version as Windows; no self-update
# On the Linux laptop: GODOT=~/.local/bin/godot VPS_DETAILS=$PWD/vpsdetails.txt <venv python> ...
# (export templates for 4.7.2: Windows + Linux release only, in ~/.local/share/godot/export_templates)
```
The Linux build doesn't update itself (Updater is Windows-only: it swaps the pack via cmd.exe).
Download page with the player changelog: `site/download/index.html`. It gets uploaded to the web root
(`/srv/mtb/web/download/`). Add a dated entry at the top for each player-facing deploy.
Domain: dirt.schoolcalender.org (Caddy). Servers: `server/` (share_server.py = maps/accounts,
mp_server.py = multiplayer, prod service `mtbmp` on 8790, beta `mtbmp-beta` still on an older mp_server.py).

## What happened Dec 11-12 (newest last), all on vps-beta and pushed
- Controller support everywhere (on-screen keyboard, paint pointer, full Workshop on a pad).
- Beanies and a toque in the Garage, with drawings and photo uploads, shown online. The prod mp_server.py has `ART_LAYERS` including "beanie".
- **Faster turning** (cornering grip, quicker lean-in, turn-in assist). **Settings > Riding > Legacy turning** brings back the pre-Dec-11 handling.
- **Rock hitboxes**: tyre "edge feelers" (`bike.gd` `EDGE_FEELERS`). Placed boulders collide with their real shape. Test `rock_steps`.
  `Bike.edge_feelers_on`, `edge_ticks` and `edge_lean_ticks` are test switches and counters only.
- Workshop: Delete-objects tool; the Clear brush also clears trees and scenery.
- Shirt and trousers move (airflow, flutter, swing). A **Bagginess** slider for the top and trousers (skin tight to "Baggiest ever", default 30, with a tick and snap).
- **MakeHuman body** (CC0) for the face, neck, arms and shins, baked onto our 16-bone rider skeleton by `tools/bake_rider_body.gd`
  (source `assets/rider/rider.fbx`, result `assets/rider/rider_body.res`). The old shapes remain as a fallback.
- Background music `assets/audio/loam bg music.mp3` loops, with a volume slider at Settings > Sound > Music. Made for the game by **cobbomusic** (Discord), credited in CREDITS.md. The user arranges any payment with him; don't put deal terms in the repo.
- Pollen and snow specks are round (they were squares).
- Settings rebuilt in the main menu's style (full screen, categories as rows). New rider stance, pedalling and idle motion, and an "about to land" air pose (`body_poses.gd`).
- **Pop crouch** is a squat now, not a fold over the bars (`rider.gd rest_pelvis` / `_torso_dir`).
- **Replay editor**: toolbar in PLAY / CAMERA / EDIT groups, each button showing its key. Camera and speed pick from lists. A Fly cam button. A timeline legend.
  Hints say what to press while a removal or slow-mo is half made, and Delete cancels it.
  **Lens & look panel**: each lens is a preset of picture settings (`ride_replay.gd` `LENS_FX` and `FX_SLIDERS`; shader
  `replay_look.gdshader` uniforms distortion, dist_scale, chroma, pixelate, sharpen, vignette, frame_aspect)
  plus depth of field on the rider (desktop only). New lenses: **Fisheye** (dark soft oval), **Old cam**, **Phone** (9:16).
  The settings are saved in clips (`"fx"`). Lens indices 8 and 9 were appended so older clips keep their lens.
- **Pause menu** in the main menu's style. The **pocket player** (an iPod-like click-wheel pause menu, `scripts/pocket_player.gd`) is a hidden
  option: click the SETTINGS title 5 times to unlock the MISC tab, then turn on "Pocket player pause menu".
  `ui_style.gd`: flat rows, light text (`INK` is light now; `INK_ON_CREAM` keeps the dark), body font Barlow Condensed Medium (OFL).

## Replay editor (Dec 12, Linux session)
- The replay renders into its own SubViewport (`ride_replay.gd` `_buf`) and the main view's 3D is off while it's open (`_use_buffer`). The look pass (`replay_look.gdshader`) draws the buffer as the picture: it supersamples lenses that enlarge the middle, the retro looks have no pixelation, and it handles the transitions.
- The edit is `_seq` (clips: source ranges `a`..`b` plus the transition into each). The playhead stays in source time (`_playhead`, the clip `_seg`), and video time is `_prog()` / `_seek_prog()`. Cuts, slow motion and keyframes are in source time; titles are in video time. The timeline panel is `scripts/replay_timeline.gd`.
- Dev checks: `--tour --look-tour` (screenshots of every lens and look) and `--tour --editor-tour [--render-test]` (see CHANGELOG).

## Open items / ideas (none in progress)
1. ~~"Sliding out too easy"~~: the user says it is fixed (2026-12-12).
2. ~~Phone lens video export~~: done (Phone, Square and 4:5 pictures render at their own shape, for example 1080x1920).
3. Replay lens presets "while riding" (the reference game applies camera presets to the live riding camera too). Not done.
4. ~~mtbmp-beta on the old mp_server.py~~: updated 2026-12-12 to the same file as prod (backup mp_server.py.bak-20261212).
5. ~~Credit the music~~: done (cobbomusic, CREDITS.md).
6. `shlarp_flat` test failure (known since before Dec 12).
7. (Superseded by "Latest" at the top: production is now 202612132031.) **Deploy of 2026-12-13 ~15:38 UTC: build 202612131536 was on production for Windows, Linux, Mac and web** (see CHANGELOG.md; earlier today 202612131404 added anonymous stats and 202612131505 rider levels / trick XP / race medals / unlockable kits). One-file builds: Windows and Linux embed the pck; `version.json` has `exe` / `exe_size` / `exe_sha256` and `loam-prod.zip` holds only `Loam/loam.exe` (checked after each deploy). The updater's apply.bat path (swap the exe, delete the old sibling `loam.pck`) is untested on real Windows. Anonymous stats: `server/share_server.py` (POST /api/stats, `stats` table) is live on prod `mtbshare` only (backup `/opt/mtbshare/share_server.py.bak-202612131404`; beta not updated); read them with `tools/stats_report.py`. Progress (XP, levels, medals) is local only (`user://progress.cfg`, scripts/progress.gd); your level rides to other riders inside the look dict as "lvl" (no server change). The Spotify callback page (`site/spotify-connect/index.html`) is kept by deploy_web_fast.py; the Spotify app's redirect URI is https://dirt.schoolcalender.org/spotify-connect and it is in development mode (only accounts under User Management can sign in; a 403 on connect is most likely that). The train weather relay (`server/mp_server.py`) is live on `mtbmp` and `mtbmp-beta` since 2026-12-13 04:32 UTC (backups `mp_server.py.bak-202612130432` in /opt/mtbshare and /opt/mtbshare-beta).
   Older: **Update deployed (2026-12-12 evening): build 202612122133 is on production for Windows, Linux and web.** Its contents are in CHANGELOG.md. The web export templates are now installed on the Linux laptop. The multiplayer server with trains is live too: `mtbmp` and `mtbmp-beta` were updated 2026-12-12 16:38 (backups mp_server.py.bak-202612121638).
   - Done, not deployed: **pop pose fix** (ce67408). Holding pop squats down over the pedals, no longer back
     onto the rear tyre (gap 0 -> 7 cm); TUCK fixed the same way.
   - Done, not deployed: **new loading screens** (`loading_screen.gd`: map picture from `assets/loading/`,
     map name + tagline, rotating tips, bottom progress bar).
   - Done, not deployed: **new players start on Ridgelands** (user's pick). `Terrain.default_style` is the
     map used when there's no save file; switching to Green Hills or resetting it writes a blank Green Hills
     save. Autotests keep Green Hills. Multiplayer note: a web or old client with no save would still
     default to Green Hills until it updates too.
   - Done, not deployed: loading-screen tip in a small box; **Community screen restyle** (full screen, map cards);
     **moderator accounts** (server `users.admin`, client `Account.is_admin`). The prod share server is updated
     (2026-12-12) and ogu (users.id 2) is admin; the game side ships with the next client deploy.
   - Maybe: LANDING uses the same low-and-back values as the old pop pose and may sit on the tyre too.
8. More riding poses to match physicsExampleB.mp4: carve (about 9-15 s), in the air, whips (about 7 s and 10.5-12 s) and landing. Only RIDING is tuned so far.

# Handoff: physics and riding vs. the reference videos

## Codex continuation

- Fresh Green Hills runs start on a new gravity-fed ridge with a gap and downhill landing. The original loop is still on the map. Version 3 sculpted saves continue to load with their original terrain and starting point.
- The ride HUD shows speed, steering and body inputs, and front/rear suspension travel. The pause menu shows run time, top speed, distance, and longest air, with settings on a separate panel. Braking and lateral tyre slip emit dust.
- A headless coast from the default spawn reached 83.3 km/h and landed 1.81 s of air without crashing. Headless checks also covered pause, settings navigation, run restart, touch gauge position, and brake dust. The shell test suite was skipped per the handoff.
- Remaining work includes high-speed carving, rider weight shifts, camera tuning, replay, and V10 attribution.
- Airborne controls now use torque-limited angular-speed targets. Releasing input damps rotation, and upright assistance fades through inversion. Timed frontflips and backflips landed on the Green Hills gap in headless runs.
- Landings use slope alignment and impact speed to tune absorption, rider crouch, sound, and screen impact. Pause → Watch replay plays back up to three minutes of the current run with scrubbing, slow motion, sound, and three camera angles.
- Settings can toggle classic Q/E whips separately from the beta air controls. Beta uses WASD for fork and nose placement and the arrow keys for rear swing and pitch trim.
- Pause → Start roller line opens a five-crest practice route. Old terrain saves gain the line when the area is untouched. The rider counter-rotates against whips, and both live riding and replay show dust from loaded turns and touchdowns.
- Trail Workshop opens with B/Select or from Pause. It supports sculpting, route and gap drafts, profile estimates, timber structures, scenery and starts, autosave and undo/redo, test rides, and opening an editor location from replay.
- The Web export defaults to Performance rendering. In desktop Chrome at 1366×768 with 4× CPU throttling, the ridge and workshop were near 60 FPS and their worst measured frames dropped from roughly 233 ms to 50 ms and 33 ms respectively. Chromebook hardware still needs a direct test. The performance pass kept the 120 Hz physics and did not change the Workshop prediction model.

## Original handoff

Written 2026-12-06 by claude-13 for the next agent (Astra).
References: `inspiration/Download(4|6|7).mp4`. Most of the riding is in Download(7). The
game shown is "MTB Sim" by @tumble.block.puzz, and the map is "Rampage 2017".
Our current state: green rolling hills, Santa Cruz V10, a skinned rider and raycast-wheel physics
(`scripts/bike.gd`).

## What the video shows (riding)

| | Video | Ours now |
|---|---|---|
| Typical speed | 55-80 km/h (HUD: 56, 58, 67; "TOP 79 KM/H" in a 14 s run) | 15-25 km/h, mostly from pedalling |
| Where speed comes from | gravity on very steep ridgelines and chutes | pedal power on gentle hills |
| Air | big drops and gaps; "LONGEST AIR 1.9 s" in a 14 s run | small hops off trail kickers, < 0.5 s |
| Turning | hard carves with ~40-50 deg lean in berms and on ridge sides; small bar angle at speed | ~10 deg lean with 17-18 deg of bar steer at 15 km/h |
| Rider | low attack crouch that moves around on the bike (BODY dial): weight back on steep faces, extended in the air | fixed stance with small offsets |
| Suspension | F/R bars visibly compress; the R bar goes red at bottom-out on landings | works in physics (sag ~0.06 of 0.22 travel), not shown on the HUD yet |
| Effects | dust roost off the rear wheel in carves and skids | none |
| Crashes | ragdoll off steep faces | ragdoll works (skinned body follows it) |

## Biggest areas to improve (in priority order)

1. **Terrain doesn't support the riding.** The video's riding is high-speed freeride down very
   steep, narrow ridgelines (Rampage), and every other gap comes from that. The green hills are too
   gentle to build 60+ km/h by gravity or launch long air. The user asked for the green map, so
   keep it, but it needs long steep descent lines, drops and big jumps (a start hill or a ridge
   line course), or the user needs to decide whether to bring back a steep map. **Ask the user.**
2. **High-speed stability and carving.** Turning at speed should be lean-driven: the bike leans
   hard (40-50 deg) with a small bar angle, and holds the carve in a berm without washing out or
   wobbling. Check that steering authority falls off with speed, that lean comes from steer input
   plus speed, and that tyre grip (MU 1.05) is enough to hold a 45 deg carve. Ours currently
   turns by bar angle at low speed and leans little.
3. **Air: big drops and landings.** The video lands 2 s airs onto steep transitions and only
   crashes on flat or bad angles. Tune landing absorption: suspension damping, the bottom-out
   spring (x > 0.18) and the rider's legs soaking the impact, so steep-to-steep landings at
   60 km/h survive while casing or flat landings punish. Also in-air control: pitch with BODY and
   whips that look like the video.
4. **Rider body movement.** The BODY dial is a 2D input in the video. The rider shifts fore/aft
   and side-to-side a lot: compresses into landings, extends in the air, weight back on steep
   faces. Ours is a fixed stance plus small offsets. This is both feel and look.
5. **Speed feel and the camera.** At 60+ km/h the chase camera, FOV and motion need to sell the
   speed. The video uses a lower, tighter follow camera and dust; ours sits higher and slower.
6. **Missing systems seen in the video** (not physics, but part of the 1:1 target):
   - a replay system (scrub, x0.25/x0.5 playback, camera modes "LOW FILMER" and "SIDE TRACK");
   - the pause menu (PAUSED, map name, RESUME / RESTART RUN / WATCH REPLAY / MAP EDITOR /
     SETTINGS / CHOOSE BIKE / CHOOSE MAP / SAVED REPLAYS / MAIN MENU, plus a THIS RUN card with
     TIME, TOP KM/H, DISTANCE and LONGEST AIR);
   - the HUD gauge cluster (big KM/H, STEER and BODY dials, F/R suspension bars);
   - wheel dust.

## Main issues / known bugs

- `scripts/gauges.gd` (the gauge cluster) is written but not wired into `hud.gd`. The video
  shows it bottom-left: speed = bike.speed*3.6, steer dial = in_steer, body dial = in_whip /
  in_pitch, F/R = (_hub_y + SUSP_DOWN)/(SUSP_UP + SUSP_DOWN).
- The pause menu is still the old settings panel (`hud.gd`).
- No wheel dust (planned as CPUParticles3D at each contact patch in bike.gd's visual section).
- The V10 rear shock is static (part of the Frame mesh), so it doesn't compress visually.
- Rider model: procedural skinned mesh (`scripts/rider_skin.gd`); it's simpler than the video's
  model. If the user has the original rider model file, swap it onto the same skeleton.
- `CREDITS.md`: the V10 author name and Sketchfab link are still TODO (CC-BY needs them; ask the user).
- Not pushed to GitHub yet. The user still needs to run `gh auth login`, and they chose a public repo.
- The user said **don't run `./run_tests.sh`** in this session. The peer session ran the 7 core tests.

## Ownership and files

See `COLLAB.md` for who owns which file. Physics is `bike.gd` (physics section), `rider.gd` pose/IK
and `ragdoll.gd`, from claude-91. Visuals are the V10 visual section of `bike.gd`,
`rider_skin.gd`, `hud.gd`, `gauges.gd` and `assets/v10/`, from claude-13.

## Physics notes (bike.gd physics section, tests): from the physics session

### Model in one paragraph
Bike and rider are one Jolt RigidBody3D (102 kg, COM (0, 0.60, 0.08), inertia (16, 11, 13)); after a crash it switches to bike-only values (14 kg, low COM) and the rider becomes a ragdoll. Everything that touches the ground is in `_integrate_forces`. Each wheel is a raycast spring/damper: the ray runs from hub+SUSP_UP along the last ground normal projected into the wheel plane, with stiffness K_SPRING plus a hard bump stop above 0.18 m. The tyres use a friction circle (MU 1.05). The longitudinal and lateral slip caps use the **effective mass at the contact patch** (`_eff_mass`), not body mass; don't revert that, because it was the cause of a self-sustaining sideways wobble. Physics runs at 120 Hz; the code assumes the dt from `st.step`.

### What is tuned and why (change these knowingly)
- **Balance/steering:** lean-to-steer. lean_target follows the stick (slew 2 rad/s, **capped at 36°**). Bar angle = the steady-state turn angle for that lean, plus a correction toward lean_target. Bar angle is limited by available front grip (`atan(WB*MU*g*0.95/v²)`), and a roll PD assist (1500/380) keeps the bike up. Gap #2 (lean-driven carving to about 45°) is mostly the **36° cap** plus the low-speed blend `(1-f_spd)` that adds direct bar steer below about 6 m/s. A 45° lean needs MU ≥ tan45 = 1.0, so raising the cap also means re-checking washout (the `carve` and `descent_carve` tests).
- **Pop:** hold to preload (pushes the bike into the ground), then release for an impulse of mass*4.6*k along (normal+UP) plus a small nose-up torque. **Air:** torques act about the bike's own axes: roll PD toward in_whip*72° (whip), yaw PD toward -in_whip*42° relative to the velocity heading or a spin, pitch from input or a hold that keeps the nose along the flight path. In the air the bars centre.
- **Wheelie:** a PD controller toward a 32° balance point, used while lean-back is held with only the rear wheel down.
- **Crash:** the torso or head shape touching any StaticBody3D, or lying upside-down and slow for 1.2 s. The wheel and frame shapes are frictionless backstops while riding (friction 0.1, 0.7 once crashed; see `_set_rider_physics`). Full friction on them snagged the wheels on hard compressions and threw the rider over the bars.

### Fragile spots
- **Big landings (gap #3):** suspension travel is short (0.18 m before the bump stop) and there are no rider "legs". A 3 m drop to flat is survived with 2 bottom-outs at about 10 m/s compression. Making steep-to-steep landings feel smooth at 60 km/h mainly needs longer, progressive travel (DH bikes have about 0.2 m, plus about 0.3 m of rider absorption). A punish rule for flat or cased landings (e.g. crash when compression speed exceeds a threshold while bottomed) doesn't exist yet. `peak_impact` and `bottom_outs` are already measured per run for exactly this.
- **Speed (gap #1):** drag is CDA 0.32 and the top pedalling speed is about 30 km/h on flat. The descent test reaches 80+ km/h on a 20° slope, so the speed problem is the terrain, not the bike physics.
- **Rider body (gap #4):** `in_pitch` (fore/aft) is the only body input; side to side is coupled to steer. A real 2D BODY input would mean moving RIDER_COM per tick. Inertia and COM can be changed live (see `_set_rider_physics`), but every change shifts wheelie and whip behaviour, so re-run the tests.
- After a crash the ragdoll and bike are not deterministic, so after-crash test stats vary run to run; everything before the crash comes out the same every run.

### Tests
- `./run_tests.sh <shot_dir> [--all] [--only a,b] [--verbose] [--realtime]`. By default it runs **7 core scenarios in about 10 s**: cruise, carve, whip_return, whip_held_landing (must crash), wheelie, descent_carve, drop_to_slope. `--all` adds standstill, pop, whip_left_return, backflip_attempt (must crash), brake, descent, descent_brake, rough, drop_3_flat and drop_7_flat (INFO only, no pass/fail).
- Fast-forward: physics_ticks 960 with time_scale 8, so every step is still exactly 1/120 s and the results are identical to the real-time game (checked). `--tour` (screenshots) always runs in real time.
- The geometry is in `scripts/test_world.gd`, far below the map at y = -400: a flat pad, a 20° descent, 3 m and 7 m drops to flat, a 9 m drop onto a 30° landing, and a log-strewn rough lane. Add a spawn to `spawns` and a scenario with `"spawn": name` in `main.gd _scenarios()`.
- Each result line reports max speed (km/h), air time, max lean, pitch and yaw, `impact` (peak suspension compression speed, m/s) and `bottom_outs`.
