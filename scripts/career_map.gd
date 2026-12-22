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

## Chapter 2 (dry season only, CareerSeason): the old way in. Over the wall by the farm gate where a
## stone's missing, along the back of the Pit's west rim, round its far end, and up behind Unit Nine's
## stump. [x, z, y], CareerMap.line() like the others; 570 m, its climbs 15 % at most (steeper than that you can't keep up with her). Ride it at 4 to
## 6 m/s. It crosses the rim path 9 m short of its end.
const OLD_WAY := [[-102.5, 198.4, 21.32], [-99.2, 195.3, 21.75], [-95.0, 193.0, 22.45], [-90.7, 191.1, 23.12], [-87.8, 188.6, 23.70], [-87.3, 185.0, 24.10],
	[-87.8, 181.0, 24.00], [-90.5, 168.0, 21.10], [-91.0, 154.0, 18.22], [-85.0, 141.0, 17.00], [-87.0, 126.0, 18.80], [-93.0, 110.0, 19.10],
	[-92.0, 92.0, 20.10], [-88.0, 75.0, 22.30], [-90.0, 57.0, 24.60], [-87.0, 38.0, 27.00], [-81.0, 20.0, 26.50], [-84.0, 0.0, 24.20],
	[-89.0, -18.0, 22.47], [-86.0, -38.0, 20.80], [-79.5, -56.0, 21.85], [-82.0, -76.0, 21.52], [-87.0, -96.0, 22.72], [-84.0, -116.0, 24.17],
	[-78.0, -134.0, 22.96], [-75.5, -150.0, 20.59], [-68.0, -164.0, 20.45], [-56.0, -172.5, 20.74], [-44.0, -179.0, 19.04], [-31.0, -182.0, 16.19],
	[-18.0, -179.5, 15.19], [-4.0, -180.0, 14.25], [9.0, -178.0, 13.20], [21.0, -175.5, 14.00], [31.0, -171.5, 15.62], [39.0, -166.0, 17.08],
	[46.0, -161.6, 18.32], [53.0, -160.6, 19.38], [59.4, -160.4, 20.36], [64.0, -156.4, 21.28], [65.0, -148.0, 22.56], [63.4, -140.4, 23.75],
	[64.8, -135.6, 24.55], [67.8, -132.4, 25.28], [71.6, -131.0, 24.75], [75.2, -132.2, 24.10], [77.0, -136.0, 23.45], [79.4, -142.0, 22.95],
	[83.0, -149.5, 23.80], [87.0, -157.0, 24.92], [91.4, -164.4, 26.02], [97.4, -171.2, 27.37]]
const OLD_WALL := [-87.6, 188.0]       # where it goes over the wall, square to it
const OLD_LOG := [463.0, 471.0]        # m along it: the log ride (CareerLand.log_top: how high its top is over the ground)
const OLD_BERMS := [[368.0, 392.0, -1.0], [554.0, 573.0, 1.0]]     # m along it from, to, the side it's on (+ right)

## Cars at the farm gate in chapter 2, first come first: [x, z, yaw (nose toward -z of it), kind, colour,
## plate, a bike rack on the back, its number]. The woods road and the way over the wall stay clear.
const GATE_CARS := [[-107.4, 193.6, 0.12, "wagon", "#59636b", "ma", true, "3BKX 71"], [-104.6, 205.8, 2.9, "wagon", "#c9c8c2", "ny", true, "LDR-4082"],
	[-138.4, 190.6, -2.08, "pickup", "#4a565c", "ma", false, "9FTP 26"], [-100.9, 206.9, 2.98, "wagon", "#2f4a6b", "ct", true, "AK 61824"],
	[-146.6, 185.4, -2.02, "wagon", "#6f2a26", "ny", true, "JHW-7710"], [-154.6, 180.2, -1.98, "wagon", "#b9bcbe", "vt", false, "HJR 305"]]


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


## In front of the walk-in clinic's door on Main Street [x, z] (store_e2 in the dry season, chapter 2).
const CLINIC := [-183.5, -161.5]


## Where a building goes (world): on its level ground, the front toward -Z. Needs the terrain made.
static func lot(id: String) -> Transform3D:
	var l: Dictionary = LOTS[id]
	var at: Array = l["at"]
	return Transform3D(Basis(Vector3.UP, float(l["yaw"])),
		Vector3(at[0], Terrain.career_floor + road_y(float(at[1])) + 0.12, at[1]))


static func lot_size(id: String) -> Vector2:
	var s: Array = (LOTS[id] as Dictionary)["size"]
	return Vector2(s[0], s[1])
