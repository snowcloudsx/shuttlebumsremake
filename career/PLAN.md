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

## Chapter 2 (2026-12-21 evening): READ THIS FOR CHAPTER 2

The user: "ok chapter 2 time use the base and split with other claude hold yourself to the same standards".
Decisions are in `career/chapter2_notes.md` ("Decided later"). The script is `career/chapter2_location_tag.md` (approved,
revision 1; the draft before it is out of date). Build what doesn't depend on the wording first. Same bar as chapter 1: small and finished,
every place real, no text standing in for a thing, every beat played through by CareerCheck `--real`.

Chapter 1 has to keep working exactly as it is: it's live. Anything new is off unless a chapter 2 flag
turns it on. A finished chapter 1 save is `chapter 1, beat 7`; chapter 2 picks up from that.

### Claude-video (the world and the bike)
- `career_strangers.gd`, `career_stranger.gd`: strangers at the Pit. They queue, ride the line, climb back up;
  contact knocks both of you down. How many: flag `strangers` (0 = none, chapter 1).
- Damage: `bike_damage.gd` (new): tires, wheels, bars, hanger and chain, brakes. What breaks them, how it rides, how
  it sounds. And one level of injury: a sprained wrist (weak front brake, less pull on the bars).
- The land in chapter 2: the dry season, the cars at the farm gate, the can in the cane, the old way in (Nora's
  trail), the back of the Unit Nine stump, the bar end there / gone, the notice on the gate.

### Ruts session (the story and the people)
- Chapters in `career_story.gd` / `career.gd`: chapter 2 as its own file `career_story2.gd`, the hand-over from a
  finished chapter 1, its seed in `career_check.gd`.
- The phone: delete a post / turn its tag off / leave it, a second message thread that can't be answered, the sponsor's
  message, somebody else's clip in the feed.
- Evan's shop: the whiteboard as something that changes, and repairs done by hand at the stand (a flat, a bent
  hanger, a wheel out of true), for your bike and for other people's.
- People: the new character on foot and on a bike (a follow ride on CareerBuddy's ways), Evan on a bike, new poses.

### THREE SESSIONS NOW (2026-12-21, 22:10, user: "there is a 3rd claude split more work with it i want this to be fully polished chapter")
This replaces the two lists above where they differ. Whatever is already claimed or started stays with whoever has it.
Claim your part in COLLAB.md before the first edit. One session in a file at a time.

**Claude-video: what rides.** Strangers and `bike_damage.gd` (yours already), the wrist. Then the people on bikes,
since you have career_buddy / people / person open: the new rider for the follow ride (rides a little ahead, looks back,
stops and waits if you lose them), and Evan on a bike. The new character's look and poses on foot too.

**Claude3 (the third session): the land in chapter 2.** Nobody has started it. Everything hangs on `season` = "dry";
at "mud" the map must be exactly today's.
1. The dry season: road dust and no slush, trail dirt dry and pale, first buds on the maples, light and sky for a dry
   Saturday (career_land*.gd, career_trees.gd, career_pit_scenery.gd, forest_cover.gd, terrain.gd's career ground).
2. Cars at the farm gate: six, on the grass and against the stone wall. `CareerTown.car()` draws one; its plate is one
   plain green box now, and plates have to tell states apart. Room to ride through. Flag `gate_cars` (how many).
3. The old way in: a grown-over trail from the wall by the gate to the back of Unit Nine's stump (bench cut under leaves,
   a soft log ride, two small berms). Rideable by a follow ride: give its line as points in career_map.gd for
   Claude-video. The missing stone in the wall. The stump's back.
4. The bar end in the berm / a fist-sized hole (`bar_end`), the ruts in the lip (`lip` = "rutted" exists), the can in the cane.
5. The post on the gate that a notice goes on, with tape (`notice`). Leave its words, the stump's letters and the plates'
   states to the script: take them from one constant, empty until the user approves it.

**Ruts session: what you do between rides.** `career_repair.gd` + `career_shop.gd` (the stand, the whiteboard, the wall
bike turned round), then `career_story2.gd`, the hand-over from chapter 1, and `career_check.gd` for chapter 2.

**Polish, all three, once it plays start to finish:** each session plays the whole chapter once with a controller and once
with keys, and writes what's wrong in COLLAB.md under the owner's name. The owner fixes it. Nobody signs off their own part.
It's done when two full `--real` runs and one run from a finished chapter 1 save have no script errors, no crash loops and
nothing on that list, and chapter 1's six beats still pass.

### APPROVED SCRIPT, AND WHO BUILDS WHAT IN EACH BEAT (2026-12-21, 22:20)
The script is `career/chapter2_location_tag.md` (revision 1, the user's own text). `chapter2_draft.md` is out of date: don't use it.
The user: "split up all the work for the chapter make sure it is perfect high standards high quality terrain and features good
sounds textures everything make sure there are no bugs". Every spoken line and sign comes from that file, word for word.
V = Claude-video, 3 = Claude3, R = ruts session. Each owner also makes the sounds and materials of their own things.

| Beat | V: what rides, who's there | 3: the land and what stands on it | R: hands, phone, words, order |
|---|---|---|---|
| 1 PLATES | 4 strangers at the top: one goes early, one stops on a landing, one pushes up the line; the white jersey cases the kicker and rides off; both go down when you hit one; the flat and how it rides | dry season; road dust; red buds; 6 cars (MA, NY, CT, one VT rental); the drone in the air; 3 ruts in the lip; the crushed can in the cane, torn edge up (its place as a constant) | 3 texts; `stepdown`-style waits; the can -> `damage.puncture`; Lucas's line |
| 2 THE BOARD | 2 riders in matching kit outside, filming the sign; Evan at the counter, wipes the board with the rag | 3 cars on Main Street that drive (or stand in traffic) and their engine sound | the flat at the stand; the board's writing, the wipe and the smear; the post choice; Mom's 3 texts |
| 3 SPONSOR INTEREST | Lucas at the stump, then at the brook, with the camcorder; strangers sitting on the rise; the white jersey digging in the berm; the crash, the wrist, him holding the bar end up | the back of the Pit worn in by strangers; the bar end in the berm, then the fist-sized hole | the request opens; three takes; the camcorder as a thing (no maker's name on it) and its tape look on the clip; the thumbnail still; the sound dropping out; Mom's 2 texts |
| 4 LIGHT DUTY | Nora on foot (forty or so, old bike, new shoes): the door, the counter, the stand; a brace on your left hand | the walk-in clinic's front on Main Street | flat, hanger and flat-spotted wheel at the stand with one good hand; pay; the board's new lines, PIT FUND $38; the white jersey's clip; the wall bike turned round; Nora's three lines by what you did |
| 5 THE OLD WAY IN | the follow ride (ahead, looks back at the corners, stops with a foot on a stump if you lose her); the weak front brake; Nora at the berm; Lucas going home alone | the wall with the missing stone; the old trail, soft log ride, 2 small berms; the stump's back: 5 sets of initials and 4-08 under moss | the lift over the wall; lines and their timing; the ride back alone |
| 6 NOTICE | Lucas digging, badly, on the other side of the lip; Evan on a bike, three of you riding up | rain in the night: a wet lip on a drying map; empty gate, tape that moves in the wind, the notice under plastic with your printout on it | the dig again (career_dig.gd); the feed store bag, the bar end into the drawer, the wall bike turned back; the printout (your handle, your caption, a still from the clip); CHAPTER END |

**The bar, for all of it**
- Real: every named thing is there, modelled, the right size, and does what the script says. No text standing in for a thing.
- Sound: everything that moves or touches makes its own sound, placed where it happens. Nothing looped so you hear the loop.
- Materials: use the photo textures and CareerKit materials chapter 1 uses; no flat untextured colour on anything bigger than a hand.
- Terrain: no floating or sunk props, no seams, nothing to get stuck on, rideable at speed. Look at it from the saddle, not from above.
- Speed: a frame in each new scene costs no more than 2 ms over the same place in chapter 1 on this PC.
- Controller and keys both, start to finish. Prompts show the right button.
- Quit anywhere, come back to the same step. Crash anywhere, get back up.
- Before DONE: a check script or `--career-check` step for it, pictures looked at, no script errors, chapter 1's six beats still pass.
- Bugs you find in someone else's part: write them in COLLAB.md under "BUGS, CHAPTER 2" with how to see them. The owner fixes them.

### The seam, chapter 2
Flags the story sets: `strangers` (how many), `season` ("mud" | "dry"), `bar_end` ("berm" | "gone"), `notice` (bool), `wrist` (0..1), `gate_cars` (how many).
Events the world raises: `hit_stranger {who, speed}`, `part_damaged {part, how}`, `part_fixed {part}`, `hurt {what}`.
Bike state is one dictionary both sides read: `Career.flag("bike", {})`, e.g. `{"tire_r": "flat", "rim_r": 0.3, "hanger": 0.0}`.

**The cast (career_cast.gd), done 2026-12-21.** One flag, `cast`: a dictionary, who -> where. Leave somebody out (or "") and they go,
when you can't see it. They answer with the event `cast` {who, what}.

| who | where | says back |
|---|---|---|
| `nora` | "gate" (on her bike before the wall; then she leads, over the wall and all the way in, by herself) | `over_wall`, `at_stump` |
| | "stump" (off the bike, by its back) / "berm" (rides down, two fingers in the hole) / "leave" (out the way she came) | `by_stump` / `at_berm`, `seen_hole` / `gone` |
| | "counter" (in by the shop door) / "pay" (the ten, takes her spoke) / "stand" (stops by you) / "out" | `at_counter` / `paid` / `at_stand` / `gone` |
| `lucas` | "hang", "trail" (big stump, camcorder down), "film" (up at his eye), "brook", "pit" (sat on the stump), "dig", "shop" | `at_trail`, `at_film`, `at_brook` when he walks there |
| | "ride" (up to the gate with you) / "home" (off by himself) | `at_gate` / `gone` |
| `evan` | "ride" | `at_gate` |
| `kit` | true: two in matching kit outside the shop, filming the sign | |
| `rise` | how many sit along the rise | |
| `jersey` | "dig" (in the landing; ride into it and you crash, `hit_stranger` {who: "jersey"}, wrist hurt) / "show" | |

Calls: `world.people.wipe_board(then)`, `world.people.bag(then)`, `world.people.put_away(then)`. Flags: `brace` (your left hand),
`start_at` (where a chapter 2 day starts). Lose Nora (17 m) and she stops at the next stump, foot up on it, until you're within 7.5 m.
Test: `--pit --season dry --damage --cast-check <dir> --scene guide|lost|berm|rise|jersey|kit|evan|lucas|nora|wipe|bag`
(`--wood`: guide/lost from the middle of the way; `--end`: evan, the last 70 m), and `--stranger-check <dir> --part laps|hit|shove|push`.

### Parts: buying them, and how they break (career_parts.gd, bike_damage.gd, career_parts_shop.gd)

Only while the flag `damage` is on (chapter 2 on). All stock, nothing rides differently from before.

- **What there is:** `CareerParts` (26 slots, names and traits from chapter2_notes.md; the prices are ours, on the scale of Evan's board). At cost (`parts_at_cost`) is x 0.63, which gives his board's $38 / $11 / $14; tires and tubes stay full price.
- **What's on:** flag `bike` -> `fit` {slot: id}, and by slot `tired`, `crack`, `heard`, `bent`, `broke`, `known`, `straight` (top of bike_damage.gd). `bike.damage.fit(slot, id, tired)` puts one on.
- **What counts:** bike_landing.gd. Hops and square landings cost nothing; poor landings (sideways, laid over, on the nose, cased) add up, a very bad crash breaks things there and then.
- **How it goes:** aluminum bends and tires, then cracks; carbon never shows anything, creaks, then goes on an ordinary landing; steel only bends. Nothing snaps before you've heard it creak four times.
- **Buying:** the red binder on Evan's counter (thing `parts`), when he's in and nobody's talking. Event `part_bought {slot, id, used, cost}`; `part_damaged {part, how}` with how "cracked" / "bent" / "snapped".
- **Never stuck:** in two and no money for even the cheapest one: that one goes on the tab. In two on a day the story has nothing at the shop (`evan_at` ""): after the crash the old part's back on, half its life gone.
- **Left out:** bar ends (Evan's purple one is the story's), and "Garbaruk" is a real firm, so it's "Garbagerack" here.
- **Tests:** `--parts-check <dir> --part break | ride | shop | bikes` (command lines at the top of career_parts_check.gd).

### Repairs on your own bike (career_bench.gd, career_fix*.gd, career_repair.gd)

- "Work at the stand" at Evan's, with your bike beside it: the right side of the list is what's wrong with it. By hand it costs only the parts (a tube $9, on the tab if you're broke); what's past saving says so.
- Not a "hold E" game: the hand moves the way you move (`swing`, `haul`, `pump`, round the wheel). E only chooses.
- Done: flat and truing on either wheel, brake pads, bent bars (aluminum once; lean too hard and it cracks). Hanger, chain, spokes and brake bleed too: one file each.
- Your own jobs aren't saved: step away and the bike's back on its wheels, half trued if it was. The story's jobs on the stand come first.
- Tests: `--repair-check <dir> --part own | own2 | mouse | true | flat | yours | hanger | again | bought`.

### Work at Evan's, any time (career_work.gd, career_theirs.gd, career_bench.gd)

- From chapter 2 on the shop's always open. Evan's where the story has him (`evan_at`), at his counter when it's "", nowhere when it's "away" (riding up with you at the end). `CareerShop.evan_at()` is the one to ask, not the flag. Chapter 1 is as it was.
- The left side of the list at the stand: three customers' bikes with what they pay, another for each one done, never the same kind twice running (flag `work`, saved; `work_last`). All eight repairs. $9 to $18, the first three what the story pays. Something broken in your hands (a hanger snapped, bars cracked, a second tube): half.
- `CareerRepair.hire(job)`; the bike's a `CareerTheirs`, with its own damage, never yours. A CareerFix must ask `r.up()` for the bike, not `r.world.bike`. Event `job_done {job, pay}`; never `repaired`, that's the story's.
- A job of the story's on the stand comes first: the list's there again once it's done. Stepping away from a customer's puts it back among the ones waiting.
- Tests: `--repair-check <dir> --part work [--job pads,bars] [--bike 0..3] | open`.

### Repairs on the trail, out of your pack (career_pack*.gd)

- A box on Evan's counter, "Stock your pack": spare tube $9 (2 fit), mini pump $22 (once), quick link $4 (2 fit). In the story's flag `pack`, saved. None of it is there before Evan has wiped the board (`board_lol` "wiped"): the story's own flat stays his. Never in chapter 1.
- Off the bike, anywhere but the shop: "Fix it here" lists what you can do. Flat (tube + pump), snapped chain (quick link), bent hanger (your hands: hang on past the creak and it snaps, and it's softer each time), bent bars (push the bike up to a tree; the same rules as the pipe at the stand). Stepping away uses nothing up.
- The hands, motions and prompts are the stand's: career_pack_hands.gd is a CareerRepair whose `_x()` is where the bike is, not the shop.
- A quick link doesn't make a worn chain new: it's set back to 0.88 worn, so it doesn't snap again at once.
- Not done: plugs, tightening bolts, one gear; what the pack weighs.
- Tests: `--pack-check <dir> --part flat | front | chain | hanger | snap | bars | bars left | shop | shut | look`, a bike's id after it for another bike (`--career --beat 7 --damage --career-check <dir>` with it).

## View counts follow how you rode it (`career_views.gd`)

The user: "make view numbers dynamic based on how clean every trick was, your total score, how many
attempts it took and everything". The script's numbers (212, 640, 2,000, 41,000) are what an ordinary
run gets; yours gets 0.5 to 4.5 times that. The factor is worked out once, when the line's done, and stays
with the post (`posts[i]["run"]["x"]`), so chapter 2's number follows from chapter 1's ride.

- Counts: how square and soft each landing was (a jump with a trick in it counts more), points as
  `combo_score.gd` counts them, tries since Lucas asked for the line (a crash or going back up is a new one),
  and a little for the longest air and top speed. `times()` is the whole formula; `PLAIN` is a run with nothing
  special in it, measured.
- `CareerViews.got(career, i, 2000)` is post i's number where the script says 2,000. A post without a run (an old
  save, a test that skips the riding) gets the script's. Use it for any new number about your clips.
- Lucas's and Evan's "Two hundred" is the clip's own number, rounded down (`said()`).
- The payout ($60) and other people's clips don't change.
- The log says what each run came to ("career: that run: ..."). Check: `tools/career_views_check.gd` (4 s).

## The shrine (hidden, 2026-12-22)

`scripts/career_shrine.gd`: on the end of the point in the lake behind Unit Nine, (229, -141.5), 120 m from any road or trail. Down the bank off Unit Nine and out along the ridge; nothing in the story mentions it and nothing should. Same place in both chapters, no heights or trees changed for it. Within 2.6 m of it, once: settings `bunny_found` and `bunny` go on.

`scripts/rider_bunny.gd`: the bunny instead of your own rider (`RiderSkin.bunny`, like `dummy`), none of the Garage's clothes on it, ears and tail on springs. Settings > Misc has the switch once it's found (`Hud.found_bunny()`, which opens the hidden Misc tab as well). Only you see it: online you look as you always do. CC BY, so it has to stay in the credits.
