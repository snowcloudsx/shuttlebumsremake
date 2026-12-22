class_name CareerWork
extends Object
## Work at Evan's, any time in chapter 2: other people's bikes, waiting to be seen to. "Evan charges them,
## and pays you for it." Three wait at a time (the flag "work", saved), and another comes in for each one
## done, so there's always money to be made. The story's own jobs aren't these: it brings those itself.
##
##   {job, bike (Bike.MODELS), wheel "r" / "f" / "new" (a whole chain) / "", colour, bad 0..1, side}

const WAITING := 3
## What Evan pays; the flat, the hanger and the wheel are the story's (CareerStory2.PAY), the rest beside them.
const PAY := {"pads": 11, "chain": 12, "spokes": 14, "bars": 14, "bleed": 18}
const COLOURS := ["#2f6f5e", "#8c2f3d", "#2c4f86", "#c4562a", "#c4b23a", "#3a3d42", "#7c8a94", "#d9d6cc", "#5b3a78"]


static func waiting() -> Array:
	var c := Career.instance
	if c == null:
		return []
	var list: Array = c.flags.get("work", [])
	while list.size() < WAITING:
		list.append(_another(list, str(c.flags.get("work_last", ""))))
	c.flags["work"] = list
	return list


## Something that isn't waiting already, nor what you've only just done.
static func _another(list: Array, last: String) -> Dictionary:
	var all := []
	for bike in Bike.MODELS.size():
		if not bool(BikeCatalog.at(bike).get("story", true)):
			continue                               # (nobody in town rides one)
		for job: String in ["flat", "true", "hanger"] + PAY.keys():
			if can_be(job, bike) and job != last and not list.any(func(j: Dictionary) -> bool: return j["job"] == job):
				all.append([job, bike])
	var kinds := {}                                # (a kind of job first, then whose: not the most common one every time)
	for a: Array in all:
		kinds[a[0]] = true
	var what: String = kinds.keys().pick_random()
	var bikes := all.filter(func(a: Array) -> bool: return a[0] == what)
	return make(what, bikes.pick_random()[1])


static func make(job: String, bike: int, wheel := "") -> Dictionary:
	if wheel == "" and job in ["flat", "true", "pads", "spokes", "bleed"]:
		wheel = "r" if randf() < 0.6 or job in ["pads", "bleed"] and bool(Bike.MODELS[bike]["hardtail"]) else "f"
	elif wheel == "" and job == "chain" and randf() < 0.5:
		wheel = "new"
	return {"job": job, "bike": bike, "wheel": wheel, "colour": COLOURS.pick_random(), "bad": randf_range(0.45, 0.8), "side": 1 if randf() < 0.5 else -1}


## Not every bike has everything, or can have it put right by hand.
static func can_be(job: String, bike: int) -> bool:
	var kind: Dictionary = BikeCatalog.at(bike)
	match job:
		"hanger": return BikeParts.stock(kind).has("mech")
		"bars": return str(CareerParts.on({}, "bar", kind)["mat"]) == CareerParts.ALLOY
		"true": return not CareerParts.is_carbon(CareerParts.on({}, "rim_r", kind))
	return true


static func pay(j: Dictionary) -> int:
	return int(CareerStory2.PAY.get(j["job"], PAY.get(j["job"], 0)))


static func title(j: Dictionary) -> String:
	var front := str(j["wheel"]) == "f"
	match str(j["job"]):
		"flat": return "Flat front tire" if front else "Flat back tire"
		"true": return "Front wheel out of true" if front else "Back wheel out of true"
		"hanger": return "Bent derailleur hanger"
		"pads": return "Worn front brake pads" if front else "Worn back brake pads"
		"chain": return "Worn-out chain" if str(j["wheel"]) == "new" else "Snapped chain"
		"spokes": return "Broken spokes, front wheel" if front else "Broken spokes, back wheel"
		"bars": return "Bent handlebar"
		"bleed": return "Spongy front brake" if front else "Spongy back brake"
	return str(j["job"])


static func whose(j: Dictionary) -> String:
	return str(BikeCatalog.at(int(j["bike"]))["name"])


## Done. `spoiled`: something broke in your hands, and what it took to put that right is out of your half.
static func done(j: Dictionary, spoiled: bool) -> int:
	var c := Career.instance
	var got := ceili(pay(j) * (0.5 if spoiled else 1.0))
	var list: Array = c.flags.get("work", [])
	for i in list.size():
		if list[i]["job"] == j["job"] and list[i]["bike"] == j["bike"]:
			list.remove_at(i)
			break
	c.flags["work_last"] = j["job"]
	c.flags["work"] = list
	c.earn(got, "Evan's shop: %s" % title(j).to_lower())
	waiting()
	return got
