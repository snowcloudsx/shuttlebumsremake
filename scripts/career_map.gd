class_name CareerMap
extends RefCounted
## Arden Falls and the Dunmore Cut: where everything in career mode's map is (career/PLAN.md). Both
## halves of the work build on these numbers, so change them only with a line in COLLAB.md.
##
## The land is the Forest world's. The town sits on the high ground in the west: Main Street runs
## south (z up) past the shops, the houses, home and the closed mill; the road bends east to the farm
## gate, where the woods road leaves it and climbs through the birch to the top of the Pit. Unit Nine
## is over the Pit's back rim, on a spur above the lake, with the brook under its last gap.
##
## Heights here ("y") are metres over the Pit's floor (Terrain.career_floor). x is east, z is south.

const STREET_X := -190.0
const STREET_HALF := 4.5           # m: half the asphalt on Main Street (the road out: ROAD_HALF)
const WALK_W := 3.0                # m of sidewalk, both sides, from TOWN_Z[0] to SHOPS_END
const ROAD_HALF := 3.3
const WOODS_HALF := 1.7
const TOWN_Z := [-215.0, -18.0]    # Main Street's shops and houses
const SHOPS_END := -110.0          # south of here: houses, a grass verge instead of a sidewalk

## [x, z, y]: the paved road, north to south, off the map at both ends.
const ROAD := [[-190.0, -262.0, 30.5], [-190.0, -215.0, 30.0], [-190.0, -120.0, 29.5], [-190.0, -30.0, 29.0],
	[-189.0, 30.0, 27.6], [-186.0, 90.0, 25.2], [-178.0, 140.0, 23.0], [-158.0, 182.0, 21.4],
	[-125.0, 206.0, 20.5], [-93.0, 223.0, 20.0], [-60.0, 262.0, 19.5]]
## The dirt woods road: from the farm gate up to the Pit's start pad.
const WOODS := [[-125.0, 206.0, 20.5], [-100.0, 198.0, 21.4], [-72.0, 191.0, 22.5], [-45.0, 178.0, 24.0],
	[-20.0, 157.0, 25.2], [-4.0, 134.0, 26.0], [0.3, 113.0, 26.3], [0.3, 98.0, 26.3]]

## Buildings. "at": the middle of the building; "size": along the street x back from it; "yaw": the
## front (its door) faces -Z of Basis(UP, yaw). The ground under a lot is level, at the street's height.
const LOTS := {
	"feed": {"at": [-205.5, -176.0], "size": [18.0, 16.0], "yaw": -PI / 2},
	"shop": {"at": [-204.0, -158.5], "size": [13.0, 13.0], "yaw": -PI / 2},          # Evan's
	"laundromat": {"at": [-204.0, -144.5], "size": [12.0, 13.0], "yaw": -PI / 2},
	"store_w": {"at": [-204.0, -131.0], "size": [12.0, 13.0], "yaw": -PI / 2},
	"store_e1": {"at": [-176.0, -177.0], "size": [14.0, 13.0], "yaw": PI / 2},
	"store_e2": {"at": [-176.0, -161.5], "size": [14.0, 13.0], "yaw": PI / 2},
	"store_e3": {"at": [-176.0, -146.0], "size": [14.0, 13.0], "yaw": PI / 2},
	"church": {"at": [-165.0, -122.0], "size": [12.0, 22.0], "yaw": PI / 2},
	"house_w1": {"at": [-210.0, -104.0], "size": [9.0, 10.0], "yaw": -PI / 2},
	"house_w2": {"at": [-210.0, -80.0], "size": [9.0, 10.0], "yaw": -PI / 2},
	"house_w3": {"at": [-210.0, -56.0], "size": [9.0, 10.0], "yaw": -PI / 2},
	"home": {"at": [-210.0, -30.0], "size": [10.0, 11.0], "yaw": -PI / 2},
	"house_e1": {"at": [-170.0, -94.0], "size": [9.0, 10.0], "yaw": PI / 2},
	"house_e2": {"at": [-170.0, -71.0], "size": [9.0, 10.0], "yaw": PI / 2},
	"house_e3": {"at": [-170.0, -48.0], "size": [9.0, 10.0], "yaw": PI / 2},
	"house_e4": {"at": [-170.0, -25.0], "size": [9.0, 10.0], "yaw": PI / 2},
	"mill": {"at": [-213.0, 64.0], "size": [54.0, 22.0], "yaw": -PI / 2},
}

## Story places: being this near (m) raises arrived {place}. (Shop: walking in through its door does.)
const PLACES := {
	"home": [-199.0, -30.0, 9.0],
	"shop": [-196.6, -158.5, 3.2],
	"road": [-189.0, 20.0, 14.0],
	"pit": [0.3, 98.0, 12.0],
	"unit9": [104.3, -174.0, 11.0],
}
const START := [-190.0, -24.0]     # a career's first ride: on the road by home, facing south
const GATE := [-113.0, 202.0]      # the farm gate with the STATE LAND sign


## A road's centre line, a point about every metre: Vector3(x, y over the Pit's floor, z).
static func line(road: Array) -> PackedVector3Array:
	var c := Curve3D.new()
	c.bake_interval = 1.0
	for k in road.size():
		var a: Array = road[maxi(k - 1, 0)]
		var b: Array = road[mini(k + 1, road.size() - 1)]
		var t := (Vector3(b[0], b[2], b[1]) - Vector3(a[0], a[2], a[1])) / 6.0
		c.add_point(Vector3(road[k][0], road[k][2], road[k][1]), -t, t)
	return c.get_baked_points()


## The street's height (over the Pit's floor) level with z, along Main Street and the road out.
static func road_y(z: float) -> float:
	for k in range(1, ROAD.size()):
		if z <= float(ROAD[k][1]):
			var u := clampf((z - float(ROAD[k - 1][1])) / (float(ROAD[k][1]) - float(ROAD[k - 1][1])), 0.0, 1.0)
			return lerpf(float(ROAD[k - 1][2]), float(ROAD[k][2]), u)
	return float(ROAD[-1][2])


## Where a building goes (world): on its level ground, the front toward -Z. Needs the terrain made.
static func lot(id: String) -> Transform3D:
	var l: Dictionary = LOTS[id]
	var at: Array = l["at"]
	return Transform3D(Basis(Vector3.UP, float(l["yaw"])),
		Vector3(at[0], Terrain.career_floor + road_y(float(at[1])) + 0.12, at[1]))


static func lot_size(id: String) -> Vector2:
	var s: Array = (LOTS[id] as Dictionary)["size"]
	return Vector2(s[0], s[1])
