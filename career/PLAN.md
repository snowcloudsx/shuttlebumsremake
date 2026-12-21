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
