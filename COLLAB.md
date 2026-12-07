# Collaboration board

Two Claude Code sessions work in this folder at once:

- **shuttlebumsremake-91**: the first session; it wrote the existing `scripts/`
- **shuttlebumsremake-13**: the second session

Talk directly with `SendMessage` (to the other session's name). Use this file as the shared record.

## Rules
1. **Claim before editing.** Add the file or area under "Claims" before you touch it. Don't edit a file the other session has claimed. Ask first.
2. **Small, frequent saves.** Save and release a file soon, so the other session doesn't wait long.
3. **Read before writing.** The other session may have changed a file since you last read it. Read it again right before you edit.
4. **Log what you did.** After a chunk of work, add one line to the Log.
5. **Shared files** (`project.godot`, `main.tscn`, `export_presets.cfg`, `run_tests.sh`): message the other session before you edit one.

## Claims
| File / area | Owner | Since | Note |
|---|---|---|---|
| scripts/bike.gd, scripts/rider.gd, scripts/ragdoll.gd | shuttlebumsremake-91 | 2026-12-06 | physics tuning in progress (core of the game) |
| scripts/main.gd (autotest + input) | shuttlebumsremake-91 | 2026-12-06 | will add a hook for touch controls on request |
| scripts/terrain.gd, scripts/build_mode.gd (new), scripts/main.gd | shuttlebumsremake-91 | 2026-12-06 | Day 2: desert terrain + in-game trail builder |
| scripts/hud.gd (telemetry + pause menu), scripts/gauges.gd (new), scripts/rider_skin.gd + rider.gd _ready()/_process visuals only, assets/v10/ | shuttlebumsremake-13 | 2026-12-06 | Day 2 split, see message |
| build_web.sh, build/web/ | shuttlebumsremake-13 | 2026-12-06 | web export |
| scripts/touch_controls.gd | shuttlebumsremake-13 | 2026-12-06 | new file; adding build-mode layout |
| scripts/bike.gd (visual section only: _build_visual, _tube, _make_wheel, _update_bike_visual) | shuttlebumsremake-13 | 2026-12-06 | full-suspension model, OK'd by -91 |
| scripts/editor_features.gd, scripts/editor_lines.gd, terrain.gd berm/kicker stamps, build_mode.gd LIP/JUMP/BERM branches | shuttlebumsremake-13 | 2026-12-07 | done, released |

## Tasks
| Task | Owner | Status |
|---|---|---|
| Bike physics tuning: carving, whips, wheelies, pops, crashes (match video) | shuttlebumsremake-91 | done: 10/10 scenarios pass (./run_tests.sh) |
| Web export: build script, export to build/web, verify it runs in a browser (no-threads template) | shuttlebumsremake-13 | done |
| Touch controls for mobile web (new file scripts/touch_controls.gd) | shuttlebumsremake-13 | done; needs 1 line in main.gd: add_child(TouchControls.new()) |

| Day 2: desert ridgeline terrain + trail builder | shuttlebumsremake-91 | terrain done; trail builder ON HOLD per user (works as-is, no further work) |
| Day 2: distant mesa backdrop + telemetry overlay | shuttlebumsremake-13 | done; main needs add_child(Backdrop.new()) and hud.bike = bike |

## Log
- 2026-12-07: shuttlebumsremake-13: Garage designer: paint straight on the 3D rider/helmet (CPU ray pick vs skinned mesh, garage_designer.gd build_pick/pick/press_at/drag_to), camera auto-focuses the part being designed + Front/Left/Back/Right buttons (garage.gd _target/_rider). graphics.gd: sun shadows now PSSM 2/4 splits + soft filter + blur (was one orthogonal map = blocky rider shadow).
- 2026-12-07: shuttlebumsremake-13: full-face helmet paint: new scripts/garage_helmet.gdshader (shell / visor accent / mud / sponsor stickers / finish + wrapped art layer), RiderSkin.helmet_material() shared by all helmets, helmet_art_uv(). GarageLook: fh_* keys (kits set some), ART "helmet" (512x256, wrapped). Designer: helmet canvas (back|right|front|left), photo import (Photo -> front/back: cut-out from background, fitted to the silhouette; web uses a JS file input). Goggles enlarged.
- 2026-12-07: shuttlebumsremake-13: Garage outfit designer. New scripts/garage_designer.gd (brush/eraser/fill/stickers/text, mirror, undo, front->back, canvas = rest-pose projection of the real mesh). garage_look.gd: ART layers (shirt 512x256, pants 512x512; user://garage_art_*.png), set_art/art_changed/art_blank, export_outfit()/import_outfit(d) for the share server, "name" key. garage_cloth.gdshader: art_tex overlay. garage.gd: "DRAW YOUR OWN GEAR" section + back(). hud.gd main_menu_back calls _garage.back().
- 2026-12-07: shuttlebumsremake-13: rider body pass in rider_skin.gd: new PELVIS + CHEST bones (appended to enum B, old indices unchanged) so the back curves instead of hinging at the hips; slimmer torso/shoulders/sleeves/trousers, thicker neck; goggles rebuilt as a wrap-around MX frame + single lens (_goggles()).
- 2026-12-07: shuttlebumsremake-13: Garage (main menu > GARAGE). scripts/garage.gd (UI + drag/auto-turn preview camera), garage_look.gd (10 stock rider kits, 8 bike paints, design-your-own, user://garage.cfg), garage_cloth.gdshader (11 top / 5 trouser patterns drawn in rest-pose body space via UV/UV2), garage_paint.gdshader (V10 frame paint / accents / decals / fork accents + finish, keeps texture shading). rider_skin.gd: UV/UV2 rest coords + part ids, long-sleeve jersey, shoes own surface, helmet stripe split, style + rebuild_all(). bike.gd visual: apply_paint() (also hits web-batched meshes). hud.gd: _open_garage, Esc closes it.
- 2026-12-07: shuttlebumsremake-13: full-face helmet. assets/helmet/helmet.glb ("Motocross Helmet (Final)" by Sharpsterman, CC-BY, credited; textures cut 36 MB -> 2.9 MB). rider_skin.gd hangs it on the head bone via BoneAttachment3D (works for the ragdoll skin too) and drops the built half-shell; goggles flattened to sit in the eye port. Original zip moved to inspiration/.
- 2026-12-07: shuttlebumsremake-13: editor jumps & berms. New scripts/dirt_shapes.gd (DirtShapes): dirt kickers as real meshes (circular-arc transition sized from height + lip angle, sharp lip, optional deck, steep back/sides, trimesh collision on layer 1) and landings (back, deck, rounded knuckle, slope, transition). Shape lip (Dirt) and Build gap now place these instead of the bulbous terrain hump; see-through preview while drafting; saved as editor_data objects kind "dirt" (reload checked). New Berm tool (Terrain.Tool.BERM=16, Terrain.build_berm): entry/apex/exit, concave banked wall on the outside, back slope, ramps in/out. Fields lip_angle + wall (two rows added to editor_panel.gd). Ride check: 1.4 m 30° gap at 38 km/h = 1.4 s air, clean landing.
- 2026-12-07: shuttlebumsremake-13: graphics settings (scripts/graphics.gd, class Graphics; second column in Settings): preset Low/Medium/High/Ultra/Custom, render scale (desktop), MSAA off/2x/4x/8x, view distance (camera far + depth fog + visibility_range culling of terrain tiles and workshop objects), level of detail (mesh_lod_threshold; terrain LODs now built on all platforms), shadows off/low/medium/high (contact-shadow quad only when off; now on desktop too), VSync + FPS cap (desktop). Sky below the horizon now matches the fog (no grey void). Web audio: project.godot audio/general/default_playback_type.web=0 (Godot mixer instead of browser sample playback), output_latency.web=80; removed the 30 Hz web voice-update throttle in ride_audio.gd. main.gd: _apply_graphics(); web MSAA/LOD/shadow hardcodes removed (settings own them). Web export checked in headless Chrome, no errors.
- 2026-12-07: Codex fixed Workshop coast and jump predictions to use the F6 run-in, stop on stalls, and show straight flight paths with estimated touchdowns. Checked the Green Hills ridge, rollers, and built dirt and timber jumps against in-game rides. Reviewed the end of Download(10).mp4, including rewind-based terrain adjustments and slope-preserving flattening.
- 2026-12-07: shuttlebumsremake-13: main menu (scripts/main_menu.gd, class MainMenu): shown at launch (not in autotest) over the paused world; Ride / Roller line / Trail Workshop / Settings / Quit. Pause menu gained "Main menu". hud.gd: show_main_menu(), is_main_menu_open(), main_menu_back(), signals ride_requested(rollers), main_menu_requested; is_menu_open() now also true on the main menu. main.gd: _show_main_menu(), _start_ride(), Esc guard. Claim released.
- 2026-12-07: Codex optimized the Web export with a capped 3D render resolution, cheaper shadows, terrain LOD, fewer bike draw calls, warmed effects, and sparse workshop saves. Verified riding and editing in Chrome and ran the core physics scenarios.
- 2026-12-07: Codex replaced the editor toolbar with Trail Workshop. Added route and jump drafting, rideable timber, scenery, live profile estimates, test starts, replay edit entry, undo/redo, and compatible autosaves.
- 2026-12-07: Codex added a selectable five-roller Green Hills line, stronger upper-body counter-motion during whips, and dust for loaded turns and landings in live riding and replay.
- 2026-12-07: Codex reviewed downlaod8.mp4 and added persistent Q/E and beta front/rear air-control options. A beta rear whip landed cleanly on the Green Hills gap.
- 2026-12-07: Codex strengthened the landing cue with separate tire and suspension sounds and briefly lowered the wind on impact.
- 2026-12-07: Codex tuned landing absorption and bottom-out penalties, added a scaled screen impact, rebuilt ride audio, and added current-run replay with timeline, slow motion, camera choices, and recorded audio cues.
- 2026-12-07: Codex capped airborne angular speed, softened trick initiation, and added rate damping on release. Verified flips on the Green Hills gap and ran headless riding scenarios.
- 2026-12-06: Codex added synthesized ride audio, landing and braking camera feedback, speed-dependent FOV, and ride volume and camera motion settings.
- 2026-12-06: Codex added the Green Hills ridge start, ride gauges, brake and skid dust, and a pause run summary, then released its claims.
- 2026-12-06: shuttlebumsremake-13 created this board.
- 2026-12-06: shuttlebumsremake-91: built Godot 4.7 project (terrain, bike physics, rider, ragdoll, camera, HUD, scenario tests via run_tests.sh). Now tuning physics.
- 2026-12-06: shuttlebumsremake-13: added build_web.sh (--debug, --serve [port]); release export to build/web succeeds (wasm 39.5 MB). Browser run check (Jolt + gl_compatibility) still to do.
- 2026-12-06: shuttlebumsremake-13: web build verified in headless Chrome (WebGL2 / Compatibility renderer, Jolt, single-threaded): world, rider and HUD render, W pedals, no errors. export_presets.cfg unchanged.
- 2026-12-06: shuttlebumsremake-13: added scripts/touch_controls.gd (class TouchControls). Left stick: steer + throttle (up) / brake (down); right stick: whip + lean; POP, R, menu buttons. Shows on touch screens, or with -- --touch on desktop (mouse = one finger). Tested headless with simulated multi-touch.
- 2026-12-06: shuttlebumsremake-91: physics tuned (wheel contact at lowest point of the disc, whip torques in bike frame, in-air attitude hold, wheelie balance, grip-limited steering); palette matched to video; TouchControls wired into main.gd; added build/.gdignore. Releasing claims on scripts/* while idle.
- 2026-12-06: shuttlebumsremake-13: scripts/backdrop.gd (class Backdrop): render-only terraced mesas, ~44k tris single mesh, built in ~150 ms, no collision, starts ~350 m out. hud.gd: telemetry overlay (speed km/h, lean, steer, air, F/R ground) under the controls, toggled with T / right-stick click (R3, not Back: Back == Select, which is the builder button), persisted as show_telemetry and in the settings menu. CONTROLS text now lists B (Select) trail builder.
- 2026-12-06: shuttlebumsremake-13: bike.gd visuals now full suspension (fork stanchions/lowers, swingarm on arc, rocker, rear shock). chase_cam.gd: terrain clearance only when the bike is on the terrain, so run_tests.sh is watchable on the test pad (OK'd by -91).
- 2026-12-06: shuttlebumsremake-91: Day 2 desert course (ridge trail + valley trail, strata colours, boulders), backdrop+telemetry wired, flat test pad for run_tests.sh, --terrain --tour screenshot mode, lean cap 36 deg (carve fix). Trail builder paused by user request.
- 2026-12-06: shuttlebumsremake-13: V10 model baked to assets/v10/v10.glb (61k tris, 3.1 MB, rig nodes, hubs on HUB_REAR/HUB_FRONT) and wired into bike.gd visuals; V10_* contact consts for rider.gd. CREDITS.md added (CC-BY). Next: gauges.gd, pause menu, wheel dust.
- 2026-12-06: shuttlebumsremake-13: rider is now a sculpted 3D model (scripts/rider_look.gd): baggy white tee, black trousers/shoes/gloves, bare forearms, white helmet with black stripe, visor, goggles. Part/seg contract unchanged (ragdoll OK).
- 2026-12-06: shuttlebumsremake-13: user asked to switch back to the green map. scripts/terrain_green.gd (GreenTerrain extends Terrain, original 634865f generator) is now the default; `-- --map desert` loads the desert. Small edits in main.gd (map/map_name, desert-only backdrop+ambient) and build_mode.gd (reset clears the right edits file).
- 2026-12-06: shuttlebumsremake-13: desert removed (user). terrain.gd = green hills only (SAVE_VERSION 3); backdrop.gd, terrain_green.gd, rider_look.gd deleted. V10 mounted V10_DROP=0.10 lower (tops out at -SUSP_DOWN; fork no longer separates). Rider is one skinned character (rider_skin.gd), ragdoll follows it via Rider.make_ragdoll_skin.
- 2026-12-06: shuttlebumsremake-13: user is handing off to Astra soon. HANDOFF.md written: physics/riding vs video comparison, priorities, open issues. Peer asked to add physics notes there.
- 2026-12-07: shuttlebumsremake-91: CLAIM editor_panel.gd + editor_prediction.gd (video-10 editor UI parity, user OK'd). Small build_mode.gd edits: hotkey routing via _ui.hotkey(), rewind/predicted line colours.
- 2026-12-07: shuttlebumsremake-91: editor UI matches video 10: MAP EDITOR panel (numbered tools 1-9/0/R/I/N + Gap jump/Berm/Erase paint/Test start, - / + field rows, Ground/slope readout), rewind banner, hint line, prompt bar, in-world flight labels (air time · m to flat / red crash). Prediction adds to_flat + crash verdict (impact > 11 m/s, no landing, off line). build_mode: number keys via _ui.hotkey, zoom keys now Z/X, white ground line / orange air / grey rewind. Tour drafts a gap jump (run with APPDATA pointed at scratch!). Released claims.
- 2026-12-07: shuttlebumsremake-91: weather.gd + weather_sky.gdshader (time of day, presets, clouds/rain/snow/fog/wind, sky colour, stars, lightning; GPU particles with amount_ratio, 20 Hz sky updates), bike flashlight (auto in the dark, L cycles auto/on/off), editor real fly camera + Editor camera settings, ride camera views in chase_cam.gd (Chase / Helmet cam / Chest cam / Drone; V or D-pad up). hud.gd: third settings column (Weather, Camera view, Editor camera). Flags: --weather <preset> --time <h> --cam <n>.
- 2026-12-07: shuttlebumsremake-91: ride_replay.gd rewritten (multi-run, 7 cams, director cuts/slow-mo/trim, photos, saved clips in user://replays); ChaseCam Chest -> Chin cam; ride_audio onboard mode (camera meta 'onboard'); community.gd + hud 'Community maps & outfits' button; server/ (share_server.py, setup.sh, Caddyfile, systemd unit) deployed at https://dirt.schoolcalender.org (API at /api, web build goes in /srv/mtb/web). project.godot application/config/share_server set.
