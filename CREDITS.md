# Credits

## 3D models

- **"Santa Cruz V10 Downhill Mountain Bicycle"** by [Arsen Ismailov](https://sketchfab.com/fdgasd7), from
  [Sketchfab](https://sketchfab.com/3d-models/santa-cruz-v10-downhill-mountain-bicycle-65e16e9785de4a019e35f599e47c9ee6),
  licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). (Uploaded January 2024. Later
  uploads with the same 599,468 faces, such as Res1n's "Santa Cruz V10 DH bicycle", look like copies of it.)
  Changes: rescaled to the game's bike geometry, split into moving parts (frame, swingarm,
  wheels, fork, bars, cranks, pedals), meshes simplified from ~597k to ~61k triangles, and
  textures downsized and re-encoded as JPEG (`assets/v10/v10.glb`). The brand markings
  (Santa Cruz, VPP, V10) were painted out and replaced with "SANTAS SHOES" in IBM Plex Sans
  (`tools/rebrand_v10.gd` / `.py`, 2026-12-13). The part makers' logos (fork, shock, tyres, brakes,
  stem, saddle, pedals, grips, chainguide) were painted out on 2026-12-16 (`tools/unbrand_textures.gd`).

- **Downhill 27.5 and Freeride 29 bike models**: two OBJ models (a 27.5" downhill bike and a 29"
  freeride bike), [CC0](https://creativecommons.org/publicdomain/zero/1.0/) (public domain; no credit
  required, listed for the record). Changes: converted with `tools/obj_bike_pieces.py` and
  `tools/prep_bike.gd`, split into moving parts with a working rear linkage, simplified to
  ~100-145k triangles, scaled to the game's rider, untextured and with no brand markings
  (`assets/tues/tues.scn`, `assets/torque/torque.scn`).

- **"Stark Varg Mx1"** by [Hari Yojuta](https://sketchfab.com/hariroosi30), from
  [Sketchfab](https://sketchfab.com/3d-models/stark-varg-mx1-50bddf268cc74f198e36068cc2e3d71c),
  licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The game's "Varg".
  Changes: rigged (split into moving parts, with a working rear linkage), thinned to fewer triangles,
  linkage and proportions fitted to the real bike's geometry and travel.

- **"KTM 450 SX-F 2026 (fan model)"** by [Dorik](https://sketchfab.com/Dorik153), from
  [Sketchfab](https://sketchfab.com/3d-models/ktm-450-sx-f-2026-fan-model-eed38ea57cef4f96835ca13397823417),
  licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The game's "MX 450 Orange".
  Changes: rigged (split into moving parts, with a working rear linkage), thinned to fewer triangles,
  stickers, lettering and slogans taken off (`assets/ktm/ktm.scn`).

- **"(FREE) Honda CRF 450"** by [Jacobdesigns](https://sketchfab.com/3d-models/free-honda-crf-450-c80f0e732e844580af412958c9d67315),
  from Sketchfab, licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The game's
  "MX 450 Red". Changes: rigged (split into moving parts, with a working rear linkage), scaled to the
  real wheelbase, thinned to fewer triangles, lettering painted over (`assets/crf/crf.scn`).

- **Light Bee 2 model** (`assets/surron/surron.scn`): the game's "Light Electric",
  [CC0](https://creativecommons.org/publicdomain/zero/1.0/) (public domain; no credit required, listed
  for the record). Changes: rigged (split into moving parts, with a working rear linkage), scaled to
  the real wheelbase, textures downsized.

- **"Bunny Furry (Commission)"** by [Colin.Greenall](https://sketchfab.com/Colin.Greenall), from
  [Sketchfab](https://sketchfab.com/3d-models/bunny-furry-commission-88eb3d8f75c44246981edb5eee940362),
  licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The hidden character.
  Changes: the shirt made longer and smoother, one piece of clothing and the body under the clothes
  removed, texture downsized to 1024 px and touched up, put on the game's own bones
  (`assets/bunny/bunny.res`, `tools/bake_bunny.gd`).

- **"Motocross Helmet (Final)"** by [Sharpsterman](https://sketchfab.com/Sharpsterman), from
  [Sketchfab](https://sketchfab.com/3d-models/motocross-helmet-final-b8487c414e6641eda2bb4c952d3772f7),
  licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
  Changes: 4096 px textures downsized to 1024 px (colour map re-encoded as JPEG) and repacked
  as `assets/helmet/helmet.glb`; sponsor stickers painted out; scaled and fitted to the rider's head.

- **"Ski Goggles"** by [BlurryRender](https://sketchfab.com/arjunmano10), from
  [Sketchfab](https://sketchfab.com/3d-models/ski-goggles-29bf30fb9c4d43548106c095505054a2),
  licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
  Changes: strap textures downsized to 512 px, unused textures dropped, repacked as
  `assets/goggles/goggles.glb`; frame flattened and scaled to the rider's face, strap stretched
  round the helmet, recoloured from the Garage.

## Audio

- **Last Lift** and **Blue Hour** (`assets/audio/last_lift.mp3` and `assets/audio/blue_hour.mp3`) are original instrumentals generated with OpenAI Sound, edited and level matched for Loam.
- **Loam Theme** (`assets/audio/loam bg music.mp3`) by **cobbomusic**, made for Loam
  and used with his permission.

- **"BMX bike pedaling and wheel hub spinning or fishing reel"** by
  [byjoshberry](https://freesound.org/people/byjoshberry/), from
  [Freesound](https://freesound.org/people/byjoshberry/sounds/460345/), licensed under
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
  Changes: 2 s of the coasting part cut from the preview (12.0-14.0 s), low frequencies below
  150 Hz removed, level raised, looped with a crossfade (`assets/audio/hub_bmx_freewheel.wav`);
  in game its playback speed follows the rear wheel ("Recorded BMX freewheel" hub in the Garage).

- **Bike touchdown** combines [Thump 2 by _stubb](https://freesound.org/people/_stubb/sounds/389630/)
  with [bike_thump.wav by ChemiCatz](https://freesound.org/people/ChemiCatz/sounds/267919/).
  Both recordings are licensed under [CC0](https://creativecommons.org/publicdomain/zero/1.0/).
  The recordings were trimmed, filtered, and mixed to mono.

## Map data

- **Virgin Ridges** (`assets/maps/virgin_ridges.bin`, `assets/maps/virgin_ridges_far.bin`): ground
  heights from the U.S. Geological Survey's [3D Elevation Program](https://www.usgs.gov/3d-elevation-program)
  (1 m lidar-derived elevation, via the 3DEPElevation ImageServer at elevation.nationalmap.gov),
  a US public domain work. The map is a 512 m square at 1 m (UTM zone 12N, centred at
  307340 E, 4115740 N, near Virgin, Utah), with the 3.6 km around it at 8 m for the distant
  ground. Changes: heights shifted so the square's lowest point is 0 m; nothing else. No
  other data about the area was used.

## Inspiration

- The game recreates an abandoned MTB sim shown in TikTok dev-log videos. Its developer gave
  permission for the recreation.

- **"Bicycle - rear hub ratchet clicking.wav"** by [jodybruchon](https://freesound.org/people/jodybruchon/), from
  [Freesound](https://freesound.org/people/jodybruchon/sounds/433861/), [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)
  (public domain). 32 single pawl clicks cut from the spin-down, high-passed and level-matched
  (`assets/audio/hub_real_clicks.wav`); the stock hub fires them at the wheel's click rate.

- **Rider body** (head, face, neck, arms, shins, eyes, eyebrows) made with
  [MakeHuman](http://www.makehumancommunity.org/) 1.3; exported models are
  [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) (public domain). Source in
  `assets/rider/` (`rider.mhm`, `rider.fbx`, eye and eyebrow textures), baked into the rider's
  rest pose and proportions by `tools/bake_rider_body.gd` (`assets/rider/rider_body.res`). The
  gloved hands are the same model's hands, curled round the grip by `tools/bake_rider_hands.gd`
  (`assets/rider/rider_hands.res`).
  The hoodie, long tee, slim and trail pants, shorts, MTB shoes and motocross boots (`assets/garments`)
  were made for Loam on that same body; models and the fitting tool in `assets_src/garments`, baked by
  `tools/bake_garments.gd`. The weave, braid and lace maps come with the MTB shoes.

- **Ground textures** for the Real life graphics style, from [Poly Haven](https://polyhaven.com/),
  [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) (public domain):
  [Leafy Grass](https://polyhaven.com/a/leafy_grass), [Grass Ground](https://polyhaven.com/a/grass_ground),
  [Red Dirt Mud 01](https://polyhaven.com/a/red_dirt_mud_01) and
  [Forest Ground 06](https://polyhaven.com/a/forest_ground_06) (`assets/realworld/`, colour at 2k,
  normal maps at 1k; desktop builds only); and, for the rocks, tree bark and the rider's cloth,
  [Rock Boulder Dry](https://polyhaven.com/a/rock_boulder_dry), [Pine Bark](https://polyhaven.com/a/pine_bark),
  [Cotton Jersey](https://polyhaven.com/a/cotton_jersey) and [Denim Fabric](https://polyhaven.com/a/denim_fabric)
  (1k; the fabrics as normal maps only).

- **Forest map plants and sand**: the leaf cards in `assets/forest/foliage.png` are cut from the
  [Poly Haven](https://polyhaven.com/) scans pine_tree_01, fern_02, shrub_03, shrub_04 and
  grass_medium_01 (`tools/forest_atlas.py`), and the ground is forrest_sand_01. All CC0.
- **Cows** at the house: "Cow" from [Farm Animals](https://opengameart.org/content/lowpoly-animated-farm-animal-pack)
  by [Quaternius](https://quaternius.com/), [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/).
- **The house sky**: [Alps Field](https://polyhaven.com/a/alps_field) from [Poly Haven](https://polyhaven.com/),
  [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) (public domain).
- **The house's furniture and surfaces**, all CC0 from [Poly Haven](https://polyhaven.com/): modern_wooden_cabinet
  (Patrik Pangerl), modern_coffee_table_01 (Amin), mid_century_lounge_chair (Kuutti Siitonen), modern_arm_chair_01
  (Vibrant Nordic), potted_plant_02 (Rico Cilliers), metal_tool_chest (Yann Kervran, John Hutcheson),
  modern_ceiling_lamp_01 and outdoor_table_chair_set_01 (James Ray Cock), stone_fire_pit (Sebastian Platen);
  wood_floor, stacked_stone_wall and weathered_plank_siding (Dimitrios Savva), the concrete (Dimitrios Savva, Rico
  Cilliers), oak_veneer_01 (Jenelle van Heerden), rough_linen (colormass, Rico Cilliers).
- **Skies** for the Real life graphics style: HDRI panoramas from [Poly Haven](https://polyhaven.com/),
  [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) (public domain):
  [Kloofendal 43d Clear (Pure Sky)](https://polyhaven.com/a/kloofendal_43d_clear_puresky),
  [Kloofendal 48d Partly Cloudy (Pure Sky)](https://polyhaven.com/a/kloofendal_48d_partly_cloudy_puresky),
  [Kloofendal Overcast (Pure Sky)](https://polyhaven.com/a/kloofendal_overcast_puresky) and
  [Qwantani Sunset (Pure Sky)](https://polyhaven.com/a/qwantani_sunset_puresky)
  (`assets/realworld/sky_*.hdr`, 2k; desktop builds only).
