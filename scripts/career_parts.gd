class_name CareerParts
extends RefCounted
## The bike parts Evan can get you, and what each is made of (career/chapter2_notes.md, "Parts list in
## full": names and traits are from there). BikeDamage asks what's on the bike, CareerPartsShop sells it.
##
## What you have on is in the story's flag "bike" -> "fit": {slot: part id}; a slot that isn't in it has
## the part the bike came with.
##
## A part: id, name, mat, kg (against the stock one), str (against the stock one), price, why, and:
##   grip, roll      tires: hold, rolling drag           pinch, rimsafe  casing / what's inside it
##   brake, cool, fade   power, how it sheds heat, how much of it goes when hot
##   life            how long it lasts, x stock          damp            fork / shock damping, x stock
##   hub             FreehubSynth profile                bolted          no hanger to bend
##   col             {BikeParts id: colour} it comes in  arms            how well you can pull on it

## id, what it's called, group, BikeParts ids it's drawn as, and how it goes: "break" (it can bend, crack
## and snap), "wear", or "" (it only differs in weight and feel)
const SLOTS := [
	["frame", "Frame", "FRAME", ["frame"], "break"],
	["fork", "Fork", "FRAME", ["lowers", "crown"], ""],
	["shock", "Rear shock", "FRAME", ["shock", "spring"], ""],
	["headset", "Headset", "FRAME", ["stem"], "wear"],
	["bar", "Handlebar", "COCKPIT", ["bar"], "break"],
	["stem", "Stem", "COCKPIT", ["stem"], ""],
	["grips", "Grips", "COCKPIT", ["grips"], "wear"],
	["saddle", "Saddle", "COCKPIT", ["saddle"], ""],
	["post", "Seatpost", "COCKPIT", ["seatpost"], ""],
	["rim_f", "Front rim", "WHEELS", ["rim"], "break"],
	["rim_r", "Rear rim", "WHEELS", ["rim"], "break"],
	["tire_f", "Front tire", "WHEELS", ["tread", "sidewall"], "wear"],
	["tire_r", "Rear tire", "WHEELS", ["tread", "sidewall"], "wear"],
	["inside", "Tubes and inserts", "WHEELS", ["sidewall"], ""],
	["spokes", "Spokes", "WHEELS", ["spokes"], ""],
	["hubs", "Hubs", "WHEELS", ["hub"], "wear"],
	["brakes", "Brakes", "BRAKES", ["caliper", "levers"], ""],
	["rotors", "Rotors", "BRAKES", ["rotor"], ""],
	["pads", "Brake pads", "BRAKES", ["caliper"], "wear"],
	["cranks", "Cranks", "DRIVETRAIN", ["cranks"], "break"],
	["pedals", "Pedals", "DRIVETRAIN", ["pedals"], "break"],
	["ring", "Chainring", "DRIVETRAIN", ["chainring"], "wear"],
	["chain", "Chain", "DRIVETRAIN", ["chain"], "wear"],
	["cassette", "Cassette", "DRIVETRAIN", ["cassette"], "wear"],
	["mech", "Derailleur", "DRIVETRAIN", ["mech"], ""],
	["bb", "Bottom bracket", "DRIVETRAIN", ["cranks"], "wear"],
]

const CARBON := "Carbon"
const ALLOY := "Aluminum"
const STEEL := "Chromoly steel"
const PLASTIC := "Plastic composite"

## What the bike comes with. `used`: Evan's got one that came off something, for less.
const STOCK := {
	"frame": {"name": "Stock frame", "mat": ALLOY, "price": 640, "used": 180},
	"fork": {"name": "Stock fork", "price": 420, "used": 130},
	"shock": {"name": "Stock shock", "price": 260, "used": 85},
	"headset": {"name": "Stocky Stock", "price": 22, "why": "Cheap, wears out quickly."},
	"bar": {"name": "Stock handlebar", "mat": ALLOY, "price": 38, "used": 15},
	"stem": {"name": "Stock stem", "price": 28},
	"grips": {"name": "Stock grips", "price": 10},
	"saddle": {"name": "Stock saddle", "price": 25},
	"post": {"name": "Stock post", "price": 70, "used": 30},
	"rim_f": {"name": "Stock rim", "mat": ALLOY, "price": 140, "used": 60},
	"rim_r": {"name": "Stock rim", "mat": ALLOY, "price": 140, "used": 60},
	"tire_f": {"name": "Stock tire", "price": 35},
	"tire_r": {"name": "Stock tire", "price": 35},
	"inside": {"name": "Plain Tubes", "price": 18, "why": "Heavy, pinch flats."},
	"spokes": {"name": "Plain Gauge", "price": 128, "why": "Heavy, very strong."},
	"hubs": {"name": "Shimono Deorr", "price": 70, "why": "Slow engagement, cheap and reliable."},
	"brakes": {"name": "Stock brakes", "price": 130, "used": 50},
	"rotors": {"name": "Stock rotors", "price": 36},
	"pads": {"name": "Organic", "price": 18, "why": "Quiet, bites well, wears fast, fades when hot."},
	"cranks": {"name": "SCRAM Descendent", "mat": ALLOY, "price": 95, "used": 35, "why": "Solid."},
	"pedals": {"name": "Stock pedals", "mat": ALLOY, "price": 32, "used": 12},
	"ring": {"name": "Stock ring", "price": 24},
	"chain": {"name": "SCRAM GX Chain", "price": 22},
	"cassette": {"name": "Stock cassette", "price": 60},
	"mech": {"name": "Shimono Deorr", "price": 48, "why": "Cheap, heavier."},
	"bb": {"name": "Stocky BB", "price": 18, "why": "Wears out in a single mud season."},
}
## What the frame itself is, on bikes that didn't come in aluminum.
const FRAME_MAT := {"dirt_jumper": STEEL}

const RIMS := [
	["ex511", "DT Twist EX 511", ALLOY, -0.02, 1.12, 155, "Dents rather than cracks.", {}],
	["flaw", "Stan's Flaw MK4", ALLOY, -0.12, 0.88, 120, "Light for aluminum, dents easily.", {}],
	["durock", "Sun Ringo Durock 40", ALLOY, 0.14, 1.28, 85, "Heavy, cheap, hard to kill.", {}],
	["envy", "Envy M8", CARBON, -0.17, 1.22, 520, "Light, stiff. Hides cracks, shatters on rocks.", {"col": {"rim": "#131416"}}],
	["wearewon", "We Are Won Convergence", CARBON, -0.10, 1.36, 410, "Built to flex a little: carbon that's more forgiving.", {"col": {"rim": "#1a1b1e"}}],
]
const TIRES := [
	["dhf", "Maxxus Minnow DHF", "", 0.0, 1.0, 46, "All-rounder, predictable.", {"grip": 1.04}],
	["asseguy", "Maxxus Asseguy", "", 0.14, 1.0, 54, "Heavy, maximum grip.", {"grip": 1.10, "roll": 1.20}],
	["mary", "Swallow Tragic Mary", "", 0.04, 1.0, 50, "Grippy in soft dirt, wears fast.", {"grip": 1.08, "roll": 1.12, "life": 0.55}],
	["wild", "Mitchelin Mild Enduro", "", 0.16, 1.0, 52, "Tough casing, heavy.", {"grip": 1.05, "roll": 1.10, "pinch": 1.10}],
	["crypto", "Incontinental Cryptototal", "", 0.06, 1.0, 48, "Hard wearing, slow-rolling.", {"grip": 1.05, "roll": 1.22, "life": 1.7}],
]
## Any tire comes in three casings: [id, name, kg, pinch, on the price, why].
const CASINGS := [
	["thin", "Thin", -0.20, 0.86, -4, "Light, pinch-flats easily."],
	["trail", "Trail", 0.0, 1.0, 0, "The middle option."],
	["dh", "Downhill", 0.28, 1.22, 8, "Heavy, very tough."],
]

const LIST := {
	"frame": [
		["nomadd", "Santa Bruise Nomadd", CARBON, -0.75, 1.24, 2100, "Light and stiff, hides damage.", {"col": {"frame": "#3f7f86"}}],
		["spire", "Transmission Spire", ALLOY, 0.0, 1.10, 980, "Mid weight. Its fatigue life counts down, and the welds crack eventually.", {"col": {"frame": "#39424c"}}],
		["meta", "Commencement Meta", ALLOY, 0.25, 1.05, 720, "Cheaper, a little heavier, very common.", {"col": {"frame": "#b9572b"}}],
		["hornet", "Dartmoore Hornet", STEEL, 1.30, 1.32, 460, "Heavy, nearly unbreakable, bends before it cracks.", {"col": {"frame": "#5a2430"}}],
		["slash", "Wrek Slash", CARBON, -0.60, 1.12, 1850, "Light. A carbon down tube that hates rocks.", {"col": {"frame": "#a8adb2"}}],
	],
	"fork": [
		["vox38", "Vox 38 Fractory", "", 0.05, 1.0, 890, "Smooth and expensive.", {"damp": 1.16, "col": {"lowers": "#c8571b"}}],
		["pyke", "RockSocks Pyke", "", -0.35, 1.0, 640, "Light, a little flexy on big hits.", {"damp": 0.94}],
		["bomber", "Marzipan Bomber Z1", "", 0.45, 1.0, 520, "Heavy and reliable.", {"damp": 1.08, "col": {"lowers": "#a62a20"}}],
		["mezzer", "Manitoo Mezzer", "", 0.0, 1.0, 700, "Stiff, niche.", {"damp": 1.12}],
		["diamond", "DUO Diamond", "", 0.10, 1.0, 760, "Lots of adjustment.", {"damp": 1.14, "col": {"lowers": "#1f5a3a"}}],
	],
	"shock": [
		["dhx", "Vox DHX-Too", "Coil", 0.25, 1.0, 480, "Heavy, stays consistent on long runs.", {"damp": 1.10, "fade": 0.0, "col": {"spring": "#d2601f"}}],
		["super", "RockSocks Super Duper Deluxe", "Air", -0.20, 1.0, 390, "Light, fades when hot.", {"damp": 1.08, "fade": 0.34}],
		["kitsune", "Cane Crook Kitsune", "Air", -0.10, 1.0, 460, "Quiet, tunable, pricier.", {"damp": 1.13, "fade": 0.14}],
		["storio", "EXIT Storio", "Coil", 0.15, 1.0, 980, "Very expensive, very durable.", {"damp": 1.20, "fade": 0.0, "col": {"spring": "#1f56a8"}}],
	],
	"headset": [
		["kong", "Chris Kong NoThreadset", "", 0.0, 1.0, 140, "Lasts forever, pricey.", {"life": 20.0}],
		["crook40", "Cane Crook 40", "", 0.0, 1.0, 55, "Mid price, reliable.", {"life": 3.0}],
		["nope_h", "Nope Headset", "", 0.02, 1.0, 85, "Durable, loud colours.", {"life": 5.0}],
	],
	"bar": [
		["fatbar", "Rentheel Fatbar", ALLOY, 0.0, 1.12, 75, "Mid weight, bends in crashes, lifespan counts down.", {"col": {"bar": "#b08d3c"}}],
		["onedown_c", "OneDown Carbon", CARBON, -0.11, 1.20, 145, "Light, damps vibration. Hidden cracks.", {"arms": 1.05, "col": {"bar": "#151618"}}],
		["atlas", "Race Faith Atlas", ALLOY, 0.03, 1.18, 80, "Stiff, bends.", {"col": {"bar": "#22252a"}}],
		["highslide", "Deety Highslide", ALLOY, 0.02, 1.08, 85, "Wide, good-looking, bends.", {"arms": 1.03, "col": {"bar": "#1f4f8a"}}],
		["bossbar", "Oddity Boss Bar", STEEL, 0.42, 1.45, 60, "Heavy, nearly indestructible.", {"col": {"bar": "#eef1f4fe"}}],
	],
	"stem": [
		["tomson", "Tomson Elite X4", "", 0.04, 1.0, 85, "Overbuilt, nearly unbreakable.", {}],
		["apex", "Rentheel Apex", "", -0.05, 1.0, 95, "Light, stiff.", {"col": {"stem": "#b08d3c"}}],
		["copper", "Deety Copperheadache", "", 0.0, 1.0, 70, "Colours, mid price.", {"col": {"stem": "#b06a3c"}}],
		["turbine", "Race Faith Turbine", "", 0.0, 1.0, 48, "Cheap, solid.", {}],
	],
	"grips": [
		["ruffian", "ODD Ruffian", "", 0.0, 1.0, 26, "Lock-on, durable.", {"life": 2.0, "arms": 1.02}],
		["chunky", "ESY Chunky", "Silicone", -0.05, 1.0, 30, "Comfortable, tears easily.", {"life": 0.6, "arms": 1.04, "col": {"grips": "#4c4f55"}}],
		["ge1", "Ergone GE1", "", 0.02, 1.0, 34, "Shaped, comfortable, mid weight.", {"life": 1.3, "arms": 1.04}],
	],
	"saddle": [
		["bolt", "WBT Bolt", "", 0.0, 1.0, 38, "Comfortable, cheap.", {}],
		["belaire", "SDQ Bel-Aire", "", -0.06, 1.0, 70, "Classic, light.", {}],
		["terra", "Fizzik Terra", "Carbon rails", -0.14, 1.0, 190, "Pricey.", {}],
	],
	"post": [
		["onedown_v2", "OneDown V2", "", 0.0, 1.0, 165, "Simple, reliable.", {}],
		["transferral", "Vox Transferral", "", -0.05, 1.0, 270, "Smooth.", {"col": {"seatpost": "#b08d3c"}}],
		["revive", "BikeJoke Revive", "", -0.03, 1.0, 290, "Can be reset by hand when it sags.", {}],
		["rigid", "Rigid Post", "", -0.35, 1.0, 25, "Never fails. No dropper.", {}],
	],
	"inside": [
		["noleaks", "Stan's No-Leaks", "", -0.24, 1.0, 26, "Light, seals small holes.", {"pinch": 1.08}],
		["crush", "CrushCore", "", 0.36, 1.0, 95, "Heavy, protects the rim.", {"pinch": 1.30, "rimsafe": 1.30, "grip": 1.02}],
		["huck", "Huck Morris", "", -0.08, 1.0, 58, "Light, protects the rim against casing.", {"pinch": 1.14, "rimsafe": 1.14}],
		["rimpakt", "Rimpakt", "", 0.10, 1.0, 46, "Cheap middle option.", {"pinch": 1.18, "rimsafe": 1.18}],
	],
	"spokes": [
		["race", "Spim Race", "", -0.12, 1.0, 190, "Butted, light, durable.", {"rimsafe": 1.06}],
		["brass", "Plain Gauge, Brass Nips", "", 0.03, 1.0, 146, "Heavier, don't corrode.", {"rimsafe": 1.04}],
		["allow", "Spim Race, Allow Nips", "", -0.18, 1.0, 210, "Lighter, and they snap.", {"rimsafe": 0.92}],
	],
	"hubs": [
		["hydro", "Industry Nein Hydro", "", 0.0, 1.0, 420, "Instant engagement, loud whine, pricey.", {"hub": 1, "life": 2.0, "col": {"hub": "#6b2fa0"}}],
		["iso", "Chris Kong ISO", "", 0.02, 1.0, 460, "Lasts for decades, pricey.", {"hub": 0, "life": 20.0, "col": {"hub": "#a8adb2"}}],
		["pro5", "Nope Pro 5", "", 0.04, 1.0, 240, "Loud, tough, mid price.", {"hub": 2, "life": 4.0, "col": {"hub": "#c8571b"}}],
		["dt350", "DT Swizz 350", "", -0.10, 1.0, 230, "Light, simple.", {"hub": 0, "life": 3.0}],
	],
	"brakes": [
		["sinner_b", "Shimono Sinner", "", 0.04, 1.0, 290, "Powerful, sudden bite.", {"brake": 1.16}],
		["code", "SCRAM Code", "", 0.0, 1.0, 260, "Smooth.", {"brake": 1.10}],
		["mt7", "Magurgle MT7", "", -0.05, 1.0, 330, "Strong.", {"brake": 1.18, "col": {"caliper": "#c6e43a"}}],
		["dhr", "TRiP DH-R", "", 0.05, 1.0, 270, "Strong, holds up to heat.", {"brake": 1.12, "cool": 1.25}],
		["dominion", "Haze Dominion", "", 0.05, 1.0, 280, "Strong, very consistent.", {"brake": 1.14, "cool": 1.15}],
	],
	"rotors": [
		["wave", "Gulfer Wave", "", -0.02, 1.0, 74, "Strong, bites quickly.", {"brake": 1.06}],
		["rice", "Shimono Rice-Tech", "", 0.0, 1.0, 88, "Stays cool.", {"cool": 1.45}],
		["hs2", "SCRAM HS2", "", 0.06, 1.0, 70, "Thick, holds up to heat.", {"cool": 1.30, "brake": 1.02}],
	],
	"pads": [
		["sintered", "Sintered", "Metal", 0.0, 1.0, 26, "Long lasting, holds up to heat, noisy.", {"life": 2.4, "fade": 0.05, "brake": 0.97}],
		["semi", "Semi-metal", "Mixed", 0.0, 1.0, 22, "Middle ground.", {"life": 1.6, "fade": 0.18}],
	],
	"cranks": [
		["nextr", "Race Faith Next R", CARBON, -0.24, 1.18, 390, "Light. Cracks on rock strikes.", {"col": {"cranks": "#141517"}}],
		["sinner_c", "Shimono Sinner", ALLOY, 0.12, 1.25, 170, "Tough, heavier.", {"col": {"cranks": "#4a4d52"}}],
		["pacing", "Profile Pacing", STEEL, 0.38, 1.5, 210, "Heavy, unbreakable.", {"col": {"cranks": "#eef1f4fe"}}],
	],
	"bb": [
		["kong_bb", "Chris Kong BB", "", 0.0, 1.0, 150, "Lasts forever.", {"life": 20.0}],
		["nope_bb", "Nope BB", "", 0.02, 1.0, 95, "Durable.", {"life": 5.0}],
	],
	"ring": [
		["wolf", "Wolf Teeth", "", 0.0, 1.0, 62, "Durable, colours.", {"life": 2.5, "col": {"chainring": "#c8571b"}}],
		["absolutely", "Absolutely Black", "", -0.02, 1.0, 68, "Oval option.", {"life": 1.6, "power": 1.03}],
	],
	"pedals": [
		["dagger", "Chromeag Dagger", ALLOY, 0.05, 1.12, 160, "Big, grippy, pricey.", {"arms": 1.05, "col": {"pedals": "#8d9096"}}],
		["vault", "DMZ Vault", ALLOY, 0.02, 1.18, 115, "Durable, classic.", {"arms": 1.03, "col": {"pedals": "#3a3c40"}}],
		["composite", "OneDown Composite", PLASTIC, -0.08, 0.94, 40, "Cheap, light. Cracks on big hits.", {"arms": 1.02, "col": {"pedals": "#c8371b"}}],
		["stomp", "Crankmothers Stomp", ALLOY, 0.0, 1.08, 95, "Comes in sizes.", {"arms": 1.03}],
		["mullet", "Crankmothers Mullet", ALLOY, 0.08, 1.08, 140, "Clips in. You can't bail as easily.", {"arms": 1.10, "clip": true}],
	],
	"chain": [
		["x12", "KNC X12", "", 0.0, 1.0, 38, "Durable, mid price.", {"life": 1.8}],
		["gold", "YBM Gold", "", -0.01, 1.0, 62, "Pretty, rust-resistant.", {"life": 1.5, "col": {"chain": "#c79a2e"}}],
	],
	"cassette": [
		["xg", "SCRAM XG-1295", "", -0.16, 1.0, 330, "Light, pricey.", {"life": 1.4}],
		["m8100", "Shimono M8100", "", -0.02, 1.0, 135, "Mid price, smooth shifting.", {"life": 1.6}],
		["garbagerack", "Garbagerack", "", -0.20, 1.0, 240, "Light, wears quickly.", {"life": 0.6}],
	],
	"mech": [
		["xt", "Shimono XT", "", -0.06, 1.15, 105, "Reliable, mid price.", {}],
		["x01", "SCRAM X01", "", -0.12, 1.0, 210, "Light, pricey, needs a hanger.", {}],
		["transfusion", "SCRAM Transfusion", "", 0.05, 1.0, 520, "Bolts to the frame without a hanger. Nearly unbendable, very pricey.", {"bolted": true}],
	],
}

const COST := 0.63                 # parts at cost, from the end of chapter 1 (his board: used rim $38, pads $11, chain $14)
const FULL_PRICE := ["tire_f", "tire_r", "inside"]        # (... and tires and tubes aren't)


static func slot(id: String) -> Array:
	for r: Array in SLOTS:
		if r[0] == id:
			return r
	return []


static func label(id: String) -> String:
	return str(slot(id)[1])


## The slots this bike has (a hardtail has no shock, a single speed no derailleur).
static func slots_of(bike: Dictionary) -> Array:
	var has := BikeParts.stock(bike)
	return SLOTS.filter(func(r: Array) -> bool:
		match r[0]:
			"shock": return not bool(bike.get("hardtail", false))
			"mech", "cassette": return has.has(r[0])
			"brakes": return has.has("caliper") or has.has("levers")
		return true)


static func _row(r: Array) -> Dictionary:
	var d := {"id": r[0], "name": r[1], "mat": r[2], "kg": r[3], "str": r[4], "price": r[5], "why": r[6]}
	d.merge(r[7])
	return d


static func stock(slot_id: String, bike := {}) -> Dictionary:
	var d := {"id": "", "mat": "", "kg": 0.0, "str": 1.0, "why": "What it came with."}
	d.merge(STOCK[slot_id], true)
	if slot_id == "frame":
		d["mat"] = FRAME_MAT.get(str(bike.get("id", "")), ALLOY)
	if slot_id == "pads":
		d["fade"] = 0.30
	return d


## Everything there is for a slot, the stock part first. (A tire's casing is picked separately.)
static func options(slot_id: String, bike := {}) -> Array:
	var rows: Array = RIMS if slot_id.begins_with("rim_") else TIRES if slot_id.begins_with("tire_") else LIST.get(slot_id, [])
	return [stock(slot_id, bike)] + rows.map(_row)


## The part with this id ("dhf:dh" is a tire in its downhill casing). One that's not known: the stock one.
static func part(slot_id: String, id: String, bike := {}) -> Dictionary:
	var bits := id.split(":")
	var out := {}
	for o: Dictionary in options(slot_id, bike):
		if o["id"] == bits[0]:
			out = o
	if out.is_empty():
		out = stock(slot_id, bike)
	if slot_id.begins_with("tire_") and bits.size() > 1:
		for c: Array in CASINGS:
			if c[0] == bits[1]:
				out["id"] = id
				out["casing"] = c[1]
				out["kg"] = float(out["kg"]) + float(c[2])
				out["pinch"] = float(out.get("pinch", 1.0)) * float(c[3])
				out["price"] = int(out["price"]) + int(c[4])
	return out


static func price(slot_id: String, p: Dictionary, used := false) -> int:
	var full := int(p["used"] if used else p["price"])
	return maxi(roundi(full * COST), 1) if bool(Career.flag("parts_at_cost", false)) and not slot_id in FULL_PRICE else full


static func is_carbon(p: Dictionary) -> bool:
	return str(p["mat"]) in [CARBON, PLASTIC]


# ---- what's on a bike (state: BikeDamage.s)

static func on(state: Dictionary, slot_id: String, bike := {}) -> Dictionary:
	return part(slot_id, str((state.get("fit", {}) as Dictionary).get(slot_id, "")), bike)


## A look with the colours its parts come in, wherever you haven't picked one yourself in the Garage.
static func dressed(look: Dictionary, state: Dictionary) -> Dictionary:
	var fit: Dictionary = state.get("fit", {})
	if fit.is_empty() or BikeCatalog.at(GarageLook.bike_for(look)).has("moto"):       # (they're not on that one)
		return look
	var out := look.duplicate()
	for sl: String in fit:
		var col: Dictionary = part(sl, str(fit[sl])).get("col", {})
		for id: String in col:
			if id == "frame":
				if not bool(out.get("frame_on", false)):
					out["frame_on"] = true
					out["frame"] = col[id]
			elif str(out.get(BikeParts.key(id), "")) == "":
				out[BikeParts.key(id)] = col[id]
	return out
