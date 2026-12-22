# Chapter 2 and game mechanics: notes

From the brainstorm with the Claude on the VPS (session of 2026-12-21, summarized by it on request).
**DECIDED** = the user said so. **IDEA** = suggested, not confirmed. **OPEN** = asked, not answered.
None of the story text here is written by the user: every quoted line is a placeholder.

---

## Decided later (2026-12-21 evening, by the user)

- **DECIDED:** acct_0408 is someone from Evan's old crew, and Lucas told them the name.
- **DECIDED:** chapter 2 ends on the state notice on the gate. The fight over it is chapter 3.
- **DECIDED:** damage in chapter 2 is the core parts done well (tires, wheels, bars, hanger and chain, brakes) plus one level of rider injury. The rest of the parts list comes in later chapters.
- **DECIDED:** Claude drafts the script as a Story room page; the user reads it before any line goes in the game. Draft 1: `chapter2_draft.md`.

---

## Chapter 2: story

- Working title "Location Tag" (IDEA).
- Theme (IDEA): chapter 1 is the rider leaving a mark on the Pit; chapter 2 is the internet leaving marks on it. Mud season ends, the trails dry, and the 2,000 views bring people.
- Central question (OPEN): "What does the spot cost now that people know about it?"

### Beat 1, "Plates"
- **DECIDED:** strangers are at the Pit, and you can collide with them. Being knocked off your own line is how you feel what the location tag cost.
- IDEA:
  - The first dry Saturday. Cars with out-of-state plates (Massachusetts, New York) at the farm gate.
  - Strangers ride the line the wrong way, stop on landings, film each other.
  - Ruts in the lip you rebuilt, an energy drink can in the raspberry cane.
  - You probably get taken out on the first run and learn to wait your turn and watch the line, without the game saying so.
  - One reckless stranger visibly cases the kicker and rides off, so the damage has a face.
  - Lucas texts "we have fans??" while you sit in the bowl.
- IDEA, how to build it: strangers replay recorded runs like the race ghost (messy ones too); each has a collision shape; contact knocks both down with the existing ragdoll; Lucas could film your first crash with one.
- OPEN: do strangers recognise you ("yo, that's the unit nine kid")? Does a crash with one cost anything (damage, money)? What happens if you land on one? Do they talk? Collisions in normal multiplayer too?

### Beats 2 to 6 (all IDEA)
2. **"The tag":** someone has written "where's the pit lol" under PIT FUND $0 on the shop whiteboard; Evan wipes it off while you watch. You choose: delete the Unit Nine post, turn the tag off, or leave it. The first choice the game remembers.
3. **"The sponsor":** a small brand offers money and parts for a video at the Pit, but wants Unit Nine and the location. Lucas is all in: it's his way out.
4. **"acct_0408":** they turn up at the gate in person: an older rider from Evan's crew ten years ago who left town, and who named the Pit. A follow ride shows the crew's original line in. At Unit Nine's berm they see the purple bar end and go quiet.
5. **"The wall":** Evan's old bike comes off the shop wall (acct_0408 asks for it, or Evan leaves it on the stand). OPEN: do you fix it; does Evan ever ride Unit Nine again (now or later)?
6. **"The notice":** a laminated state notice on the farm gate: "UNAUTHORIZED TRAIL CONSTRUCTION, DUNMORE CUT". The chapter ends on it, or on Evan reading it. OPEN: chapter 2's ending, or chapter 3's main conflict?

### Who acct_0408 is (OPEN)
Options offered: (1) someone from Evan's old crew, (2) a state land manager, (3) the timber company coming back to log the Cut, (4) Lucas, who told someone the name. Suggested: 1 and 4 together (the sponsor comes through the old crew member, and Lucas gave them the name). Not picked.

### Other open questions
- Does Lucas fall out with you in chapter 2? What changes for good by the end? What's the final image?
- Which chapter 1 setups pay off: the bar end and the bike on the wall, PIT FUND, the location tag, acct_0408, the sponsor, Lucas wanting out.
- PIT FUND $0: do you ever add to it?
- If you bought the $140 online wheel in chapter 1, does the game remember?
- Someone could quote your own captions back at you.

### Characters
- **Mom (DECIDED):** never seen, only on the phone. You can't text back, to her or anyone. She's a steady reminder that what you do has consequences: proud of you, wants you safe, loves you, wishes she saw you more. Read receipts stay: she sees you read them and keeps texting.
  - The user said this was being overcomplicated. Dropped: texts generated from game state, location tracking, unanswered messages as a mechanic, "Ok." as a warning sign, a defined job for her.
  - Placeholder texts (not canon): "Saw your video. You're crazy. Proud of you." / "Be safe." / "Home late tonight, leftovers in the fridge." / "Maybe Sunday we get pancakes?" / after a crash: "Call me when you can. I know you can't. Just be safe."
- Evan, Lucas, acct_0408: nothing new decided beyond the beat ideas.
- Places: nothing new decided (the Pit, Unit Nine, the shop and the farm gate come up in the ideas).

---

## Mechanics (whole story)

**DECIDED:** all of this applies to the whole story except chapter 1's scripted bent wheel. No setting or difficulty option for any of it.

### Crash damage
- **DECIDED:** realistic crash physics; riding badly has consequences. A crash damages what that kind of crash really would. Worse crashes do more. Damage isn't instant breakage. The carbon / aluminium / steel trade-off.
- IDEA, materials:
  - **Carbon:** lightest; rarely shows damage; can take a hidden crack from a hard hit, then fails suddenly later under a normal load.
  - **Aluminium:** middle weight; bends and dents where you see it; fatigue life counts down, then it cracks (it does break eventually).
  - **Steel (chromoly):** heaviest; bends instead of breaking; often can be straightened; almost never fails.
  - Weight changes handling: heavy wheels spin up slower and whip harder; a light bike moves more in the air.
- IDEA, crash to parts:

| Crash | Parts damaged |
|---|---|
| Casing (rear wheel hits the lip) | Rear rim (flat spot, dent), pinch flat, shock bottoming. Severe: cracked rim, frame bottom, cranks |
| Short onto the front | Fork, front rim, headset, bars, stem |
| Overshoot to flat | Both wheels, shock, frame, pedals, cranks |
| Over the bars | Bars (carbon risk), levers, shifter, stem, saddle |
| Lowside | Derailleur and hanger, pedals, lever ends, saddle |
| Side load in a berm | Wheel tacos, especially one already damaged |
| Every landing | Small wear on everything (aluminium fatigue) |

- IDEA, how you notice (mostly sound and feel): bent hanger skips gears; dented rim thumps each turn and pulses the brakes; bent bars pull to one side; cracked carbon gives a faint creak (the only warning); worn shock is softer and bottoms more. Evan can find hidden damage, often by sound.

### Failing mid-ride
- **DECIDED:** parts can fail while riding, but only where it's realistic.
- IDEA: each part has a strength that damage lowers; it breaks when the load beats what's left. Nothing breaks cruising on a road. Always some warning first (carbon's is quietest).
- IDEA, where: landings (bars, rims, frame, fork); takeoffs and pumping (shock, fork, spokes); hard pedalling (chain, freehub, cranks); hard braking (hoses, pads, rotors); berms (wheels taco, tyres roll off); rocks (rims, tyres, derailleur, pedals).

### Riding it damaged
- **DECIDED:** a part that isn't fully broken can be ridden, with matching effects (the user's example: a flat tyre has less grip).
- IDEA:

| Damage | Effect |
|---|---|
| Soft or flat tyre | Less grip on that end, squirm in berms, rim strikes. Fully flat: on the rim, rim wrecked fast |
| Dented or out-of-true rim | Thump, brake drag, wobble |
| Broken spoke | Tick; more wobble per spoke lost; weaker to side loads |
| Bent bars | Pulls to one side |
| Bent hanger | Chain skips under power |
| Blown shock | Bouncy; kicks you nose-heavy on takeoff |
| Leaking fork | Harsh, bottoms out |
| Worn pads or bent rotor | Longer stops, drag |
| Bent or missing pedal pins | Feet slip off |
| Snapped chain | Coast and push; a quick link fixes it |
| Snapped hanger | Convert to one gear |

- IDEA, cascade: soft tyre, then dented rim, then weak spokes, then a taco.

### Repair or replace
- **DECIDED:** it depends on what's wrong.
- IDEA, three levels:
  - **On the trail, from your pack:** plug or tube, air, quick link, bend the hanger back (it might snap), tighten bolts, straighten bars, convert to one gear. What you carry weighs something and costs money.
  - **At the shop:** true wheels, spokes, bleeds, bearings, fork and shock service, straighten steel. Aluminium can be straightened once, and it's weaker after.
  - **Replace only:** cracks, any carbon damage, tacoed rims, snapped levers, worn tyres and chains.

### Parts
- **DECIDED:** "perfect, that's a good list": the full list of parts, each with its failures and at least three parody-named options based on real parts. Prices for Evan's board and the tyre casings weren't separately confirmed.
- Caveat raised: the names closest to real brands (Chris Kong, KNC) are the riskiest if the game is sold.
- The full list is in "Parts list in full" at the end.

### Rider injury
- **DECIDED:** the rider gets hurt. You can ride injured, but risk worse. Serious injuries are compressed but still matter. The story keeps going during injuries and shipping waits, because you're doing things in that time.
- IDEA:
  - Crash to injury: over the bars (wrist, collarbone, shoulder); foot off a pedal (shins from pins, ankle); lowside (road rash on hip and elbow, knee); flat landing (heels, ankles, back); head (concussion, the helmet has to be replaced).
  - Levels: scrapes (no time off); sprain (real 1 to 3 weeks: 2 to 3 game days); fracture (real 6 to 8 weeks: one story arc with time skips like "Three weeks later"); bad fracture or surgery (only from re-injury while riding hurt).
  - Effects: a sore wrist weakens braking, an ankle weakens landings, a concussion blurs vision.
  - While hurt: work at Evan's shop and learn repairs (money), film Lucas, light trail work, the phone story, optional rehab.
  - Gear: full-face or half-shell helmet, knee pads, goggles: protection traded against heat and weight.

### Medical bills
- **DECIDED:** there are bills. Insurance: the user's "maybe" (OPEN).
- IDEA: walk-in clinic (cheap, can't treat fractures); X-ray (needed to know if it's broken); ER (expensive); surgery (huge); treat it yourself (free, may heal wrong). Insurance: none / Mom's work family plan with a deductible / sponsor coverage with conditions (content, location, big hits; they can drop you). The bill pushes you toward the sponsor.

### Time
- **DECIDED:** time passes during injuries and shipping, and the story fills it.
- OPEN: a day-by-day calendar or not.

### Not discussed yet
Exact prices, injury lengths as numbers, chapter 2's length, money beyond the $300 start, the rider's handle.

---

## Other things from that session
- On the VPS they only brainstorm, no building (the user's call).
- The Story room isn't on the VPS: hosting it at /storyroom was dropped for brainstorming.
- The VPS repo (/root/shuttlebumsremake, branch vps-beta) was reset to origin at 9f8f5f1; the old local commit c3131d4 (a Dec 9 replay 4K export) is kept on branch backup/vps-beta-before-pull-20261221.
- Its memory note with the short form of these decisions: /root/.claude/projects/-root-shuttlebumsremake/memory/career-mode-status.md (on the VPS).

---

## Parts list in full

Written out again by the VPS Claude on request, copied from that conversation.

This is the list as I gave it earlier in the session. The user approved it overall ("perfect, that's a good list"). I've copied it from the conversation, so nothing here is reconstructed.

**Prices:** I said the prices fit Evan's chapter 1 parts board (spokes $4, tyre $35, rim $60 used / $140 new), but I only gave prices for four items: Plain Gauge spokes $4, Plain Tube $9, worn pads ("PADS $18") and the SCRAM GX Chain ("CHAIN $22"). Everything else has no price.

**Materials:** I gave a material for frames, forks, rims, bars, cranks and pedals, and coil or air for shocks. Parts without one are marked "not given".

---

### Frame

**How it fails:**
- Cracked down tube: a rock strike on a carbon frame, or a hard case → creaks, then fails.
- Cracked chainstay: repeated casing, or chain slap → a creak when pedalling.
- Cracked bottom bracket shell: flat landings from big overshoots → (no symptom given).
- Cracked head tube or welds: short landings onto the front wheel; aluminium cracks at the welds over time → (no symptom given).
- Bent dropout: a crash onto the drive side → the wheel sits crooked, shifting goes wrong.
- Worn pivot bearings: mud, water, time → knocking from the rear end, gritty suspension.
- Loose linkage bolt: no regular checks → clunk on landings; left long enough, the bolt falls out.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Santa Bruise Nomadd | Santa Cruz Nomad | Carbon | Light and stiff, hides damage. Lifetime warranty, but only if you send the bike away for weeks |
| Transmission Spire | Transition Spire | Aluminium | Mid weight, fatigue life counts down, welds crack eventually |
| Commencement Meta | Commencal Meta | Aluminium | Cheaper, a little heavier, very common |
| Dartmoore Hornet | Dartmoor Hornet (dirt jump) | Chromoly steel | Heavy, nearly unbreakable, bends before it cracks |
| Wrek Slash | Trek Slash | Carbon | Light; a carbon down tube that hates rocks |

### Fork

**How it fails:**
- Scratched stanchion: crashes or grit → oil leaks past the seal; slowly loses damping.
- Worn bushings: age → clunking, play when you rock the bike on the front brake.
- Bent lowers or stanchions: a big crash or coming up short → the fork binds or sticks.
- Air spring seal failure: age or a crash → the fork sags and sits low.
- Damper failure: overheating on long runs → bouncy, like a pogo stick.
- Cracked crown or steerer: very rare → catastrophic, the front end lets go.
- Bottoming out: short landings → a metallic clank; repeated hits damage the internals.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Vox 38 Fractory | Fox 38 Factory | Alloy, coated stanchions | Smooth and expensive. Needs regular servicing |
| RockSocks Pyke | RockShox Pike | Alloy | Light, a little flexy on big hits |
| Marzipan Bomber Z1 | Marzocchi Bomber Z1 | Alloy, coil option | Heavy, reliable, rarely needs servicing |
| Manitoo Mezzer | Manitou Mezzer | Alloy | Stiff, niche; parts are harder to find in town |
| DUO Diamond | DVO Diamond | Alloy | Lots of adjustment; set it up wrong and it rides badly |

### Rear shock

**How it fails:**
- Blown seals: age, mud → oil on the shock body; rebound too fast, the bike kicks you.
- Fade: overheating on long runs → damping goes soft halfway down.
- Bottoming out: casing, flat landings → a harsh clank; eventually internal damage.
- Worn bushings: age → a small knock with every bump.
- Broken coil spring: rare, from metal fatigue or wrong preload → (no symptom given).
- Cracked eyelet: a big crash or a bad bolt → catastrophic.

| Name | Based on | Type | Trait |
|---|---|---|---|
| Vox DHX-Too | Fox DHX2 | Coil | Heavy, stays consistent on long runs |
| RockSocks Super Duper Deluxe | RockShox Super Deluxe | Air | Light; fades when hot |
| Cane Crook Kitsune | Cane Creek Kitsuma | Air | Quiet, tunable, pricier |
| EXIT Storio | EXT Storia | Coil | Very expensive, very durable, rarely needs work |

### Rims

**How it fails:**
- Dent or flat spot: casing, rocks, too little tyre pressure → a thump every turn; the tyre may lose air.
- Out of true: side loads, crashes → the rim wobbles and rubs the brake.
- Taco (folded sideways): hard side loads in berms, especially on an already weak wheel → the ride is over.
- Cracked rim: repeated hits on aluminium, or a single sharp hit on carbon → sudden failure on carbon.
- Broken bead hook: a rock strike → the tyre won't seal or stay on.
- Spoke hole cracks: fatigue on aluminium → spokes lose tension, the wheel loses true.

| Name | Based on | Material | Trait |
|---|---|---|---|
| DT Twist EX 511 | DT Swiss EX 511 | Aluminium | Mid weight, dents rather than cracks |
| Stan's Flaw MK4 | Stan's Flow MK4 | Aluminium | Light for aluminium, dents easily |
| Sun Ringo Durock 40 | Sun Ringlé Duroc 40 | Aluminium | Heavy, cheap, hard to kill |
| Envy M8 | Enve M8 | Carbon | Light, stiff, warranty; hides cracks, shatters on rocks |
| We Are Won Convergence | We Are One Convergence | Carbon | Built to flex a little; carbon that's more forgiving |

### Hubs

The game already has three hub sounds: stock, high engagement and BMX freewheel.

**How it fails:**
- Broken pawl or worn ratchet: power hits, age → the freehub slips; you pedal and nothing happens, often mid-jump.
- Worn bearings: water, mud → grinding, play when you rock the wheel.
- Bent axle: a big flat landing → the wheel binds.
- Loose end caps → the wheel shifts in the frame, the brake rubs.
- Freehub body notches: a cassette on a soft aluminium freehub body → the cassette sits crooked, shifting suffers.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Shimono Deorr | Shimano Deore | Not given | Stock. Slow engagement, cheap and reliable (the game's 54 POE hub) |
| Industry Nein Hydro | Industry Nine Hydra | Not given | Instant engagement, loud whine (the game's 690 POE hub), pricey |
| Chris Kong ISO | Chris King ISO | Not given | Rebuildable, lasts for decades, pricey |
| Nope Pro 5 | Hope Pro 5 | Not given | Loud, tough, mid price |
| DT Swizz 350 | DT Swiss 350 | Not given | Light, simple, easy to service |

### Spokes and nipples

**How it fails:**
- Broken spoke: fatigue, a crash, a derailleur in the spokes → a tick each turn, the wheel goes out of true, more spokes follow (the chapter 1 wheel).
- Loose nipple: low tension → the wheel goes out of true slowly.
- Aluminium nipple corrosion: salt, mud → nipples snap off.

| Name | Based on | Material | Trait | Price |
|---|---|---|---|---|
| Plain Gauge | Generic straight-gauge spokes | Not given | Heavy, very strong | $4 on the board |
| Spim Race | Sapim Race | Not given | Butted, light, durable | — |
| Brass Nips | Brass nipples | Brass | Heavier, don't corrode | — |
| Allow Nips | Aluminium nipples | Aluminium | Lighter, corrode and snap | — |

### Tyres

**How it fails:**
- Pinch flat ("snakebite"): casing at low pressure → two holes next to each other, instant flat.
- Sidewall cut: rocks, slash piles → slow leak or instant flat; sealant can't fix it.
- Puncture: thorns, the raspberry cane → slow leak, sealant may seal it.
- Burping: hard corners at low pressure → you lose air in the berm.
- Rolled off the rim: very low pressure in a berm → sudden crash.
- Worn out knobs: use → less grip, especially under braking.
- Torn knobs: hard braking, skidding → grip goes in patches.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Maxxus Minnow DHF | Maxxis Minion DHF | Not given | All-rounder, predictable |
| Maxxus Asseguy | Maxxis Assegai | Not given | Heavy, maximum grip |
| Swallow Tragic Mary | Schwalbe Magic Mary | Not given | Grippy in soft dirt, wears fast |
| Mitchelin Mild Enduro | Michelin Wild Enduro | Not given | Tough casing, heavy |
| Incontinental Cryptototal | Continental Kryptotal | Not given | Hard wearing, slow-rolling |

**Casing choices (any tyre):**
- **Thin:** light, pinch-flats easily.
- **Trail:** no trait given beyond being the middle option.
- **Downhill:** heavy, very tough.

### Tubes, tubeless and inserts

**How it fails:**
- Tube: pinch flat, puncture, valve torn off.
- Tubeless: sealant dries up after months, a leaking valve, sheared valve core.
- Insert: moves out of place after a big hit; more pressure needed to seat the tyre.

| Name | Based on | Material | Trait | Price |
|---|---|---|---|---|
| Plain Tube | Generic tube | Not given | Heavy, pinch flats | $9 |
| Stan's No-Leaks | Stan's NoTubes sealant | Not given | Light, seals small holes; dries up | — |
| CrushCore | CushCore insert | Not given | Heavy, protects the rim, prevents burps | — |
| Huck Morris | Huck Norris insert | Not given | Light, protects the rim against casing | — |
| Rimpakt | Rimpact insert | Not given | Cheap middle option | — |

### Handlebar

**How it fails:**
- Bend: crashes on aluminium or steel → bars sit crooked, the bike steers off-centre.
- Crack: hidden damage on carbon after a crash, or over-tightening at the stem → a creak, then a snap: a sudden crash.
- Stem clamp marks: over-tightening → a starting point for cracks.
- Fatigue crack: aluminium after years of use → cracks at the clamp.
- Rotating in the stem: a loose clamp → the bars roll forward on landings.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Rentheel Fatbar | Renthal Fatbar | Aluminium | Mid weight, bends in crashes, lifespan counts down |
| OneDown Carbon | OneUp Carbon | Carbon | Light, damps vibration; hidden cracks |
| Race Faith Atlas | Race Face Atlas | Aluminium | Stiff, bends |
| Deety Highslide | Deity Highside | Aluminium | Wide, good-looking, bends |
| Oddity Boss Bar | Odyssey (BMX) | Chromoly steel | Heavy, nearly indestructible; the dirt jumper option |

### Bar ends and plugs

These tie to the purple bar end in chapter 1.

**How it fails:**
- Lost plug: a crash → the open bar end can cut into the rider in the next crash (a real injury risk).
- Crushed or cracked plug: crashes → needs replacing.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Plain Plug | Stock plastic | Plastic | Pops out in crashes |
| Purple Anno Cap | Anodised alloy (Evan's) | Alloy | Stays in, comes in colours |
| Oddity Plug | BMX alloy plugs | Alloy | Bolted in; never falls out |

### Stem

**How it fails:**
- Loose bolts: not checked → bars slip in crashes.
- Stripped threads: over-tightening → (no symptom given).
- Cracked stem: a big crash → very rare, catastrophic.
- Bent steerer clamp: a crash with the bars hitting the ground → (no symptom given).

| Name | Based on | Material | Trait |
|---|---|---|---|
| Tomson Elite X4 | Thomson Elite X4 | Not given | Overbuilt, nearly unbreakable |
| Rentheel Apex | Renthal Apex | Not given | Light, stiff |
| Deety Copperheadache | Deity Copperhead | Not given | Colours, mid price |
| Race Faith Turbine | Race Face Turbine | Not given | Cheap, solid |

### Headset

**How it fails:**
- Loose headset: not checked → a knock on braking.
- Pitted bearing: a loose headset ridden too long → "notchy" steering that sticks in one spot.
- Worn bearing: water, mud → grinding when you turn.
- Cracked cup: a crash on the front → rare.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Chris Kong NoThreadset | Chris King NoThreadset | Not given | Rebuildable, lasts forever, pricey |
| Cane Crook 40 | Cane Creek 40 | Not given | Mid price, reliable |
| Nope Headset | Hope headset | Not given | Durable, loud colours |
| Stocky Stock | Generic stock | Not given | Cheap, wears out quickly |

### Grips

**How it fails:**
- Rotating grip: a slip-on grip in the rain → hands slip.
- Torn grip: crashes → blisters.
- Worn grip: use → less control.

| Name | Based on | Material | Trait |
|---|---|---|---|
| ODD Ruffian | ODI Ruffian | Not given | Lock-on, durable |
| ESY Chunky | ESI Chunky | Silicone | Comfortable, tears easily |
| Ergone GE1 | Ergon GE1 | Not given | Shaped, comfortable, mid weight |

### Brakes (levers, calipers, hoses)

**How it fails:**
- Bent lever: crashes → feels wrong, but works.
- Snapped lever: bad crashes → no brake on that side.
- Cracked lever body (master cylinder): a big crash → fluid leaks, the brake fades out.
- Torn or kinked hose: a crash, catching on a stump → a sudden total loss of that brake.
- Air in the system: the bike stored upside down, or a damaged hose → the lever goes spongy and pulls to the bar.
- Fade or boil: long runs on hot brakes → the lever goes soft partway down.
- Loose caliper bolt: not checked → squeal, rubbing; the caliper can come off.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Shimono Sinner | Shimano Saint | Not given | Powerful, sudden bite |
| SCRAM Code | SRAM Code | Not given | Smooth, bleeds easily, levers bend |
| Magurgle MT7 | Magura MT7 | Plastic lever body | Strong, its lever body can crack |
| TRiP DH-R | TRP DH-R Evo | Not given | Strong, holds up to heat |
| Haze Dominion | Hayes Dominion | Not given | Strong, very consistent |

### Rotors

**How it fails:**
- Bent rotor: a crash or rock strike → rhythmic rubbing.
- Warped rotor: overheating → pulsing when braking.
- Worn thin: use → weaker braking; eventually cracks.
- Contaminated rotor: oil, chain lube → squealing, very weak braking.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Gulfer Wave | Galfer Wave | Not given | Strong, bites quickly |
| Shimono Rice-Tech | Shimano Ice-Tech | Not given | Stays cool |
| SCRAM HS2 | SRAM HS2 | Not given | Thick, holds up to heat |

### Brake pads

**How it fails:**
- Worn pads: use; wears faster in mud → (no symptom given). The game's "PADS $18".
- Down to the backing plate: worn pads not replaced → metal on metal, which wears out the rotor too.
- Glazed pads: overheating → squealing, weaker brakes.
- Contaminated pads: oil → weak brakes until replaced.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Organic | Organic pads | Resin | Quiet, bites well, wears fast, fades when hot |
| Sintered | Sintered pads | Metal | Long lasting, holds up to heat, noisy |
| Semi-metal | Mixed | Mixed | Middle ground |

The only pad price I gave was the generic "PADS $18" from the board. It wasn't attached to any one pad type.

### Derailleur and hanger

**How it fails:**
- Bent hanger: the most common real failure, from crashing on the drive side → shifting skips, gears jump.
- Snapped hanger: a big crash → no gears; walk home or convert to one gear.
- Derailleur in the spokes: a badly bent hanger, or a shift into the spokes → disaster: the derailleur breaks, spokes snap, the wheel locks.
- Bent derailleur cage: a rock strike → the chain rubs.
- Worn clutch: age → the chain slaps the frame and drops off.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Shimono XT | Shimano XT | Not given | Reliable, mid price |
| SCRAM X01 | SRAM X01 | Not given | Light, pricey, needs a hanger |
| SCRAM Transfusion | SRAM Transmission (T-Type) | Not given | Bolts to the frame without a hanger. Nearly unbendable, very pricey |
| Shimono Deorr | Shimano Deore | Not given | Cheap, heavier, the game's stock part |

### Chain

**How it fails:**
- Stretch (wear): use → wears out the cassette and chainring; skips under power.
- Snapped chain: shifting under load, a bad link → you pedal into nothing and crash.
- Stiff link: mud, a crash → the chain jumps on one tooth each turn.
- Dropped chain: rough ground, no chain guide → you pedal and nothing happens.
- Rust: rain without lube → squeaks, wears faster.

| Name | Based on | Material | Trait | Price |
|---|---|---|---|---|
| KNC X12 | KMC X12 | Not given | Durable, mid price | — |
| SCRAM GX Chain | SRAM GX | Not given | Stock option | "CHAIN $22" |
| YBM Gold | YBN gold | Not given | Pretty, rust-resistant | — |

### Cassette

**How it fails:**
- Worn cogs: a worn chain → skipping in the most-used gears.
- Bent cog: a crash → bad shifting in one gear.
- Notched freehub body: see Hubs.

| Name | Based on | Material | Trait |
|---|---|---|---|
| SCRAM XG-1295 | SRAM XG-1295 | Not given | Light, pricey |
| Shimono M8100 | Shimano XT M8100 | Not given | Mid price, smooth shifting |
| Garbaruk | Garbaruk | Not given | Light, wears quickly |

I used the real name "Garbaruk" here, not a parody, so it still needs one.

### Cranks

**How it fails:**
- Cracked crank arm: a pedal strike on a rock with carbon cranks → hidden, then the arm snaps.
- Bent crank arm: a crash → the pedal stroke feels wrong.
- Stripped pedal threads: pedals installed wrong or loose → the pedal falls out.
- Loose crank bolt: not checked → creaking; eventually the arm falls off.
- Bent spindle: hitting the ground hard → a wobble in the stroke.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Race Faith Next R | Race Face Next R | Carbon | Light, warranty; cracks on rock strikes |
| Shimono Sinner | Shimano Saint | Aluminium | Tough, heavier |
| SCRAM Descendent | SRAM Descendant | Aluminium | Stock, solid |
| Profile Pacing | Profile Racing (BMX) | Chromoly | Heavy, unbreakable; the dirt jumper option |

### Bottom bracket

**How it fails:**
- Worn bearings: water, mud → grinding when pedalling, play in the cranks.
- Creaking: dirt in the threads, or loose → creaks every pedal stroke.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Chris Kong BB | Chris King | Not given | Rebuildable, lasts forever |
| Nope BB | Hope | Stainless | Durable |
| Stocky BB | Generic | Not given | Wears out in a single mud season |

### Chainring and chain guide

**How it fails:**
- Bent teeth: a rock or log strike → the chain jumps.
- Worn teeth (shark fin shape): a worn chain → the chain skips under power.
- Broken guide: a rock strike → the chain drops off.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Wolf Teeth | Wolf Tooth | Not given | Durable, colours |
| Absolutely Black | Absolute Black | Not given | Oval option |
| MRB SXg | MRP SXg (guide) | Not given | Holds the chain on, protects the ring |
| e*fourteen LG1 | e*thirteen LG1 (guide) | Not given | Tough, heavier |

### Pedals

**How it fails:**
- Bent or snapped pins: rock strikes → less grip; the feet slip off.
- Cracked pedal body: a big rock hit on a composite (plastic) pedal → (no symptom given).
- Bent spindle: hard pedal strikes → the pedal wobbles.
- Worn bearings: water, mud → the pedal spins roughly, or has play.
- Unscrewed pedal: loose, or installed wrong → strips the crank threads.

| Name | Based on | Material | Trait |
|---|---|---|---|
| Chromeag Dagger | Chromag Dagga | Aluminium | Big, grippy, pricey |
| DMZ Vault | DMR Vault | Aluminium | Durable, classic |
| OneDown Composite | OneUp Composite | Plastic composite | Cheap, light; cracks on big hits |
| Crankmothers Stomp | Crankbrothers Stamp | Aluminium | Comes in sizes |
| Crankmothers Mullet | Crankbrothers Mallet (clipless) | Aluminium | Clips in; you can't bail as easily |

### Seatpost (dropper)

**How it fails:**
- Won't stay down or won't come up: a stretched cable, dirt, failed hydraulics → stuck in one position.
- Sagging post: air in the post's cartridge → drops slowly under weight.
- Side play: worn bushings → the saddle wobbles.
- Bent post: a crash into the saddle, or with the post at full height → won't move.
- Slipping in the frame: a loose seat clamp → (no symptom given).

| Name | Based on | Material | Trait |
|---|---|---|---|
| OneDown V2 | OneUp V2 | Not given | Simple, reliable |
| Vox Transferral | Fox Transfer | Not given | Smooth, needs servicing |
| BikeJoke Revive | BikeYoke Revive | Not given | Can be reset by hand when it sags |
| Rigid Post | Fixed post | Not given | Never fails; no dropper |

### Saddle

**How it fails:**
- Bent rails: a hard case into the seat → the saddle tilts.
- Torn cover: crashes → cosmetic, but uncomfortable when wet.
- Cracked shell: a big crash → the saddle shifts under you.

| Name | Based on | Material | Trait |
|---|---|---|---|
| WBT Bolt | WTB Volt | Not given | Comfortable, cheap |
| SDQ Bel-Aire | SDG Bel-Air | Not given | Classic, light |
| Fizzik Terra | Fizik Terra | Carbon-rail option | Pricey; the carbon rails crack |

---

### Failures that span several parts

- **Loose thru-axle:** not tightened → the wheel shifts and the brake rubs; in the worst case the wheel comes out.
- **Rattling bolts:** each crash loosens some bolts across the bike → something to check at the shop.
- **Rusty, muddy bike:** mud season → everything wears faster if you don't clean the bike. That fits the story's setting.

### Note on the names

The names are clearly parodies, which is the usual practice. But the closer a name is to the real brand (Chris Kong, KNC), the more risk it carries. If the game is ever sold, it's safer to move a few of those further from the original.

## Decided 2026-12-21: buying parts and how they break are built now
The user asked for both. What there is and how it works: "Parts" in PLAN.md. Prices are ours. Still only notes: repairs out of a pack, more injuries, helmets and pads, doctor's bills.
