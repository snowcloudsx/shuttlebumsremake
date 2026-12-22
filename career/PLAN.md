# Career mode: build plan and work split

The story: `career/chapter1_slash_pile.md` (chapter 1, "Slash Pile", revision 2) and
`career/characters.md`. They're copied from the user's Story room (`C:/Users/dev/storyroom`, a
local writing app: `start.bat`, pages are JSON in `pages/`). The Story room is the source. If the
writing changes there, copy it here again. **Don't rewrite story text in code without the user.**
Every line in the game comes from these files, word for word.

The user's bar: chapter 1 has to be polished enough that playtesters see the standard. Build it
small and finished, not wide and rough.

## Two tracks (two Claude sessions)

Each track owns its files. Log CLAIM / DONE in COLLAB.md as usual. Talk through COLLAB.md, or
SendMessage when both sessions are running.

### Track A: the career layer (the "ruts session")
Everything that isn't the world: what you carry, what you read, what you're told to do.
- `scripts/career.gd` (new, `class_name Career`): the save (`user://career.cfg`): chapter, beat,
  money ($300 at the start), flags, posts (views, comments shown), handle. Static API, below.
- `scripts/career_story.gd` (new): runs chapter 1 beat by beat. It shows the objective, waits
  for the world's signals, fires texts, dialogue, comments and money changes, and saves at each beat.
- `scripts/career_phone.gd` (new): the phone. Messages (Lucas), the feed (your posts, comments
  ticking in, view count), the post screen (clip, handle, caption, location tag on by default),
  bank, the parts board (Evan's whiteboard prices, "at cost" later), the online-store wheel offer,
  and notification banners.
- `scripts/career_dialogue.gd` (new): spoken lines (Evan, Lucas) as subtitles, plus the rider's
  "talking sound" (no words).
- The clip → post flow: uses `ride_replay.gd` (the last N seconds), trims and posts.
- Hooks: main menu CAREER row (`main_menu.gd`), `main.gd` start / leave career.

### Track B: the world (the other session)
Everything you ride, walk or dig in:
- **Arden Falls**, a Vermont mill town in mud season, as its own map:
  - the road out of town, past the closed mill with its rusted ARDEN FALLS LUMBER sign;
  - Main Street: Evan's shop between the feed store and the laundromat;
  - the farm gate with the STATE LAND sign, the woods road, the stone wall;
  - the Dunmore Cut (a logged hillside with second-growth birch), and the slash piles.
- **The Pit:** a bowl of limbs and stumps with raspberry cane at the edges, and three lines.
  - The first line: an easy kicker, then more jumps, ending at the step-down.
  - The step-down's lip is a state: wet (darker dirt) or dry. Riding it wet collapses it, bends
    the rear wheel and leaves a rut. Later it's roped off with baling twine until it's rebuilt.
  - Unit Nine: a painted 9 on the stump; a long run-in; three tabletops that get bigger; a gap
    over the brook; a steep berm landing. A purple bar end is half-buried in the berm.
  - The seep at the bottom of the Pit, which the dig uses for water.
- **Evan's shop** as a place you walk into (`walker.gd`, like the house):
  - the bell over the door: a brake caliper on a bungee;
  - the truing stand, the whiteboard parts board, and the counter (the shovel lies on it in beat 4);
  - the old bike on the wall, cleaner than anything else, with one purple bar end.
- **The dig (beat 4):** cut out the soft layer, rebuild in thin packed layers. The soil's
  moisture decides it: a squeeze test in the hand, waiting for sun, carrying water from the seep.
  Air pockets show as soft spots under a test roll. The lip is done after 3 slow rolls without
  giving. Build it on the terrain editing that already exists (terrain_jumps.gd, the lip brush).
- **Bike damage:** the bent rear wheel. It ticks, wobbles, and can fold if ridden. Walking the
  bike home is the safe choice. It gets repaired at the shop.

## The seam between the tracks

Track B raises events. Track A listens and decides what they mean for the story. Neither track
calls into the other's internals. The world never knows which beat it is; the story never moves
dirt.

```
Career.event(name: String, data := {})      # the world calls this; the story listens
Career.place: String                         # "road", "pit", "shop", "unit9"... the world sets it
Career.flag(name) / Career.set_flag(name, v) # shared state (e.g. "lip_wet", "stepdown_roped")
Career.world_state() -> Dictionary           # what the world needs to show: lip wet/dry/rutted/rebuilt,
                                             # rope up, time of day, wheel bent, shovel on the counter
```
The world's events (names are the contract, add more in COLLAB.md):
- `arrived(place)`: rode or walked into a place
- `jump_landed {id, clean}` and `jump_failed {id, why: "short" | "long" | "crash"}`, with ids for
  every jump in the Pit, such as `pit_kicker`, `pit_stepdown`, `unit9_t1`.. `unit9_t3`, `unit9_brook`
- `stepdown_hit_wet`: the lip collapsed and the wheel bent (the world has already done both)
- `line_cleared {id}`: `pit_line`, or `unit9` once the whole line is ridden clean
- `dig_done`: the lip passed its 3 test rolls
- `used {thing}`: walked up to something and pressed use (`shop_door`, `parts_board`, `counter`,
  `wall_bike`, `shovel`)
- `wheel_folded`: the bent wheel was ridden too far

The story's commands to the world go through `Career.set_flag` plus a `world_changed` signal that
the world re-reads: rope up or down, the shovel on the counter, morning or evening, and Evan placed
at the stand, on the trail or at the bench.

## Order of work
1. Track A: `career.gd` + the phone with beat 1's texts, from the main menu, on a placeholder map
   (any existing map), so the career layer can be tested before the world exists.
   Track B: the Pit's first line and the step-down on its own map.
2. Beat 1 → 2 end to end: ride to the Pit, the wet lip, the bent wheel, the shop, spokes.
3. Beat 3: the clip and the post screen. 4: the dig. 5 and 6: Unit Nine, the ending.
4. A polish pass on every beat with the user. Timings, sounds, the feed's pacing.

## Second round (2026-12-21): the real town. READ THIS FIRST

The user played the first version: "literally everything about the story should be done, this is
incredibly unpolished and jank. The jumps work, but the surrounding area doesn't make sense. The
game should have a full map with the real store in person and the houses. Everything should match
the writing." And: "split work with other claude". So: one map, no F10, no text standing in for a place.

`scripts/career_map.gd` (CareerMap) says where everything is: roads, building lots, story places.
Both halves build on it, so nobody has to wait. Lots are level and `CareerMap.lot(id)` gives the
transform (front toward -Z, y = the ground). Colours, wear and season come from the script: mud season,
bare grey maples, brown slush, dusk.

### Claude-video: the land and what you do on it
- `career_land.gd`: the ground (roads, lots, Pit, spur, brook), the asphalt, slush, stone wall, farm gate
  and STATE LAND sign, birch and bare maples, the seep. `career_pit*.gd`, Unit Nine (jumps, the 9 on the stump,
  the bar end in the berm).
- `career_foot.gd`: off the bike and on foot anywhere, pushing the bike, use prompts; arrivals; goal marker.
- The dig (beat 4), the wheel, time of day, `career_world.gd`, terrain / main hooks.

### Ruts session: the buildings and the people
- `career_town.gd` (`class_name CareerTown`, `static func create(world: CareerWorld) -> Node3D`): every lot:
  the mill (ARDEN FALLS LUMBER, rusted), feed store, laundromat (closed Tuesdays), storefronts, church, houses,
  home, plus street lamps, wires, parked cars. Solid shapes to ride and walk into.
- `career_shop.gd` (`class_name CareerShop`, same create): Evan's shop at the "shop" lot, a real room
  you walk into from the street, everything the script names (caliper bell on a bungee, truing stand, whiteboard in
  his handwriting with PIT FUND $0, counter, shovel from flag shovel_on_counter, the clean old bike with one
  purple bar end). Things you can use: `world.add_use({"at": Vector3 (world), "label": "...", "use": "counter", "near": 1.6})`
  raises `used {thing}`. Raise `Career.set_place("shop")` when the player is inside the door.
- `career_people.gd` (`class_name CareerPeople`, same create): Lucas and Evan as real figures (RiderSkin), placed and
  posed from the story's flags (evan_at, and add lucas_at), looking at you, lines coming from them.
- The story layer: real clips in the phone (ride_replay), the review screen, the ending's reply / ignore / post
  choice, no F10 in normal play, controller support for the phone and handle.

career_world.gd creates CareerTown, CareerShop and CareerPeople by itself as soon as their scripts exist.
Start straight in: `-- --career`; anywhere on the map: `-- --career --at <place or lot id>`.
