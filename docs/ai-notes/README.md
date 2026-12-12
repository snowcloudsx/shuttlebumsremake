# AI working notes

Notes the AI sessions kept while building the game: `COLLAB.md` (shared log and handoffs),
`HANDOFF.md`, and the original brief (`instructions.md`). They are history; the code is the
source of truth. See the README at the project root for how the project is laid out.

## Old paths

The notes refer to the old flat `scripts/` folder. Where each file went:

| Old | New |
|---|---|
| `main.tscn` | `src/game/main.tscn` |
| `scripts/main.gd` | `src/game/main.gd` |
| `scripts/build_info.gd` | `src/core/build_info.gd` |
| `scripts/updater.gd` | `src/core/updater.gd` |
| `scripts/graphics.gd` | `src/core/graphics.gd` |
| `scripts/util.gd` | `src/core/util.gd` |
| `scripts/race.gd` | `src/game/race.gd` |
| `scripts/bike.gd` | `src/bike/bike.gd` |
| `scripts/tire_dust.gd` | `src/bike/tire_dust.gd` |
| `scripts/crash_dust.gd` | `src/bike/crash_dust.gd` |
| `scripts/tire_tracks.gd` | `src/bike/tire_tracks.gd` |
| `scripts/carve_ruts.gd` | `src/bike/carve_ruts.gd` |
| `scripts/ride_shadow.gd` | `src/bike/ride_shadow.gd` |
| `scripts/ride_shadow.gdshader` | `src/bike/ride_shadow.gdshader` |
| `scripts/garage_paint.gdshader` | `src/bike/garage_paint.gdshader` |
| `scripts/rider.gd` | `src/rider/rider.gd` |
| `scripts/rider_body.gd` | `src/rider/rider_body.gd` |
| `scripts/rider_skin.gd` | `src/rider/rider_skin.gd` |
| `scripts/body_poses.gd` | `src/rider/body_poses.gd` |
| `scripts/ragdoll.gd` | `src/rider/ragdoll.gd` |
| `scripts/pose_codec.gd` | `src/rider/pose_codec.gd` |
| `scripts/garage_cloth.gdshader` | `src/rider/garage_cloth.gdshader` |
| `scripts/garage_helmet.gdshader` | `src/rider/garage_helmet.gdshader` |
| `scripts/goggle_band.gdshader` | `src/rider/goggle_band.gdshader` |
| `scripts/chase_cam.gd` | `src/camera/chase_cam.gd` |
| `scripts/head_cam.gd` | `src/camera/head_cam.gd` |
| `scripts/pov_fisheye.gdshader` | `src/camera/pov_fisheye.gdshader` |
| `scripts/terrain.gd` | `src/world/terrain/terrain.gd` |
| `scripts/terrain_ground.gdshader` | `src/world/terrain/terrain_ground.gdshader` |
| `scripts/terrain_jumps.gd` | `src/world/terrain/terrain_jumps.gd` |
| `scripts/dirt_shapes.gd` | `src/world/terrain/dirt_shapes.gd` |
| `scripts/freeride_shapes.gd` | `src/world/terrain/freeride_shapes.gd` |
| `scripts/bank_wall.gd` | `src/world/terrain/bank_wall.gd` |
| `scripts/map_scenery.gd` | `src/world/scenery/map_scenery.gd` |
| `scripts/trees.gd` | `src/world/scenery/trees.gd` |
| `scripts/trail_ground.gd` | `src/world/scenery/trail_ground.gd` |
| `scripts/trail_props.gd` | `src/world/scenery/trail_props.gd` |
| `scripts/trail_rocks.gd` | `src/world/scenery/trail_rocks.gd` |
| `scripts/undergrowth.gd` | `src/world/scenery/undergrowth.gd` |
| `scripts/canopy_light.gd` | `src/world/scenery/canopy_light.gd` |
| `scripts/weather.gd` | `src/world/weather/weather.gd` |
| `scripts/weather_sky.gdshader` | `src/world/weather/weather_sky.gdshader` |
| `scripts/ride_audio.gd` | `src/audio/ride_audio.gd` |
| `scripts/ride_sound_bank.gd` | `src/audio/ride_sound_bank.gd` |
| `scripts/freehub_synth.gd` | `src/audio/freehub_synth.gd` |
| `scripts/ambience.gd` | `src/audio/ambience.gd` |
| `scripts/hud.gd` | `src/ui/hud.gd` |
| `scripts/gauges.gd` | `src/ui/gauges.gd` |
| `scripts/main_menu.gd` | `src/ui/main_menu.gd` |
| `scripts/touch_controls.gd` | `src/ui/touch_controls.gd` |
| `scripts/icons.gd` | `src/ui/icons.gd` |
| `scripts/ui_style.gd` | `src/ui/ui_style.gd` |
| `scripts/ui_pointer.gd` | `src/ui/ui_pointer.gd` |
| `scripts/landing_edge.gdshader` | `src/ui/landing_edge.gdshader` |
| `scripts/start_wheel.gd` | `src/ui/start_wheel.gd` |
| `scripts/loading_screen.gd` | `src/ui/loading_screen.gd` |
| `scripts/garage.gd` | `src/garage/garage.gd` |
| `scripts/garage_designer.gd` | `src/garage/garage_designer.gd` |
| `scripts/garage_look.gd` | `src/garage/garage_look.gd` |
| `scripts/body_editor.gd` | `src/garage/body_editor.gd` |
| `scripts/build_mode.gd` | `src/workshop/build_mode.gd` |
| `scripts/editor_features.gd` | `src/workshop/editor_features.gd` |
| `scripts/editor_lines.gd` | `src/workshop/editor_lines.gd` |
| `scripts/editor_panel.gd` | `src/workshop/editor_panel.gd` |
| `scripts/editor_prediction.gd` | `src/workshop/editor_prediction.gd` |
| `scripts/block_sculpt.gd` | `src/workshop/block_sculpt.gd` |
| `scripts/trace_line.gd` | `src/workshop/trace_line.gd` |
| `scripts/ride_replay.gd` | `src/replay/ride_replay.gd` |
| `scripts/replay_shots.gd` | `src/replay/replay_shots.gd` |
| `scripts/avi_writer.gd` | `src/replay/avi_writer.gd` |
| `scripts/net.gd` | `src/online/net.gd` |
| `scripts/net_buffer.gd` | `src/online/net_buffer.gd` |
| `scripts/net_hud.gd` | `src/online/net_hud.gd` |
| `scripts/remote_rider.gd` | `src/online/remote_rider.gd` |
| `scripts/co_edit.gd` | `src/online/co_edit.gd` |
| `scripts/community.gd` | `src/online/community.gd` |
| `scripts/account.gd` | `src/online/account.gd` |
| `scripts/test_world.gd` | `src/debug/test_world.gd` |
| `scripts/physics_park.gd` | `src/debug/physics_park.gd` |

The test drives, benchmarks and screenshot tours that were in `main.gd` are now in
`src/debug/autotest.gd`. The input actions that `main.gd`, `build_mode.gd` and `hud.gd` added in
code are now in `project.godot` (Project Settings › Input Map). The nodes `main.gd` made with
`.new()` are now in `main.tscn`, and their `_ready()` is now `setup()`, called by `main.gd`.
