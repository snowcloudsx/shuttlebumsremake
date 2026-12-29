# Loam feature gaps from the Downloads clips

Reviewed six playable MTB videos against the local vps-beta working tree at 143a0ef plus local changes. This is a visual review of sampled frames and a code comparison. The clips establish what a player can see and control. They do not establish how the other game's physics works.

## 1. Keep jump predictions visible while sculpting

In `gapcontroler2.mp4` at 00:18, 00:26, 00:34 and 00:40 the builder raises and flattens dirt while watching a projected flight and the ground profile. The red flight at 00:26 ends up green by 00:40. The builder can see the effect of each stroke without switching back to a line tool.

- **Pin a trail line.** Offer Off, Line and Line + graph for other tools. Recalculate the pinned path from the actual ground while using Raise, Smooth, Flatten and Roughen. Keep the brush active.
- **Colour each flight by landing severity.** Show horizontal distance, airtime, takeoff speed and impact expressed as an equivalent flat drop. Keep distance to the end of the landing as a separate measurement. Mark a missed landing or off-line flight explicitly.
- **Put the flight on the profile.** Draw each airborne arc over the terrain graph. Show both the whole route and a close view centred on the brush, with distance ticks and the active section highlighted.
- **Summarize the whole line.** Show run-in speed, jump count, longest gap and hardest touchdown separately. A short jump onto flat can be the hardest hit.
- **Tint the terrain.** Make grade colours visible on the ground around the line, with adjustable opacity. The clip's menu at 00:01 offers a see-through option.
- **Keep the controller in the build loop.** Give the player a shortcut to change run-in speed while shaping the lip, as shown at 00:08. Retain the current test-from-cursor and test-last controls.

Loam already has a coasting simulation, 3D flight paths, a grade graph and touchdown warnings. See `scripts/build_mode.gd` (`_update_preview`), `scripts/editor_panel.gd` (`Profile`, `update_profile` and `_place_flight_labels`) and `scripts/editor_prediction.gd` (`_coast`). The profile currently depends on a line tool. All 3D air arcs are orange and the graph draws terrain only. The summary takes impact from the longest flight. For an equivalent flat drop, use the squared normal impact speed divided by twice gravity and label it as an estimate.

**First test** — build two jumps, pin the line, then lower the second landing using only a controller. The arc, graph and worst-impact summary should update together. Undo should recover the previous prediction. Reuse the editor preview timer and refresh only when the relevant ground or speed changes.

## 2. Add optional riding telemetry

The four panels in `gapcontroler2.mp4` at 00:48–00:52 show how the bike responds to the gap. Loam's `scripts/hud.gd` has text telemetry and `scripts/gauges.gd` shows current fork and shock travel.

| Panel | What to add | First useful test |
| --- | --- | --- |
| Suspension | Rolling fork and shock traces, peak travel and separate bottom-out counts | Compare a smooth landing with a case |
| Tyres | Front and rear grip circles showing cornering, drive and braking demand, with an airborne state | Brake into a turn and watch the available grip change |
| G-force and lean | Acceleration plot plus separate bike and body lean angles | Compare a berm with a flat turn |
| Rider loads | Hands, left foot, right foot and tyre load split | Shift weight and brake, then unload over a crest |

Start with suspension because Loam already tracks travel and bottom-outs. Expose actual tyre forces and limits before displaying grip percentages. Separate hand and foot loads need validation or an explicit estimate label. Keep each panel optional, sample into fixed-size histories and stop drawing when hidden.

## 3. Bring back direct manipulation of riding poses

In `WhipEditorAndPhysicsExampleC.mp4` at 00:17–00:26, the rider stays frozen in a whip. The player selects a knee and then the cranks. Coloured handles distinguish changes to the simulation from cosmetic adjustments.

Loam's Body → Shape menu already holds poses and offers sliders. `scripts/body_editor.gd` contains the joint handles, crank rotation, undo and camera presets, but its header says it is disconnected. I found no live entry point. Offer **Edit on rider** from the current pose and keep changes in the active moveset. Check that undo, left/right linking and returning to riding preserve the selected pose.

## 4. Smaller additions worth testing

- **Pinch brush.** `MapEditor1.mp4` at 00:28 and the gap clip list Roughen / pinch. Loam's reverse Roughen smooths. The label is visible, but the precise tool behaviour is unclear. A useful version would tighten a broad crest or berm edge without raising the whole area.
- **Helmet roll range.** `physcisexampleA.mp4` at 00:23–00:31 shows pronounced horizon movement. Loam's `scripts/head_cam.gd` limits ordinary lean roll to ten degrees each way. A separate roll limit could let riders try a more banked view while retaining the existing stability control. This is a tuning suggestion, not a measured camera match.
- **Gap test comparison.** An extension beyond the footage would compare the predicted touchdown with a kept test ride from `scripts/trace_line.gd`. Show how far short or long the rider landed and their actual takeoff speed.

## Already covered

- `MapEditor1.mp4`, 00:12–00:24 and 00:48–01:07 — Low filmer, Side track, slow motion, cuts, replay navigation, trimming, saving clips and photos have equivalents in `ride_replay.gd` and `replay_shots.gd`.
- `physicsExampleB.mp4`, 00:04–00:21 — jump lines, whips, berms and large limestone rock gardens already have equivalents. `trail_rocks.gd` specifically describes boulder bands with a rideable line through the middle.
- `Download.mp4` — early grass terrain, chase camera, aerial rotations, crashes and resets are covered.
- The gap clip also shows existing controller support, spawn flags, undo, slope-preserving flattening and testing from the cursor. The missing part is keeping the feedback visible through the edit.

`physicsDAndFirstPerson.mp4` was a 511-byte HTML page. First-person observations above come from the playable A clip. One unrelated file was excluded. Audio was not reviewed.
