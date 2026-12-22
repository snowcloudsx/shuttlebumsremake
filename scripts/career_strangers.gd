class_name CareerStrangers
extends Node3D
## The strangers at the Pit in chapter 2 (career/PLAN.md): how many is the story's flag `strangers`
## (0 = nobody, all of chapter 1). They queue at the top beside the start, go one after another, and
## don't all look first. Nothing tells you to wait: run into one and you both go down, and the story
## hears hit_stranger {who, speed}.
##
## Without a story: `--strangers n`; `--stranger-check <dir>` tests them (CareerStrangerCheck).

## looks: does he look down the line before he goes, and brake for somebody lying in it;
## early: he goes before the one ahead is out of the way; kicker: the share of its speed he takes the
## first lip at (under 1: he cases it); text: s he stands on the second landing with his phone;
## lies: s he stays down; wait: s at the front before he goes.
const WHO := [
	{"id": "jersey", "bike": "v10", "frame": "#22252a", "looks": false, "early": false, "kicker": 0.80, "text": 0.0, "climb": 3.5, "lies": 2.4, "wait": 2.0,
		"look": {"helmet": 0, "fh_shell_on": true, "fh_shell": "#ececea", "fh_accent_on": true, "fh_accent": "#1b1d20", "fh_clean": true, "top_style": 1, "top_pattern": 0, "top_a": "#f4f4f1", "top_b": "#1b1d20", "top_fit": 45,
			"bottom_style": 0, "bottom_a": "#16181b", "bottom_b": "#e8e8e4", "gloves": "#e8e8e4", "shoes": "#1b1c1e", "hair": "#5a4030"}},
	{"id": "early", "bike": "fr29", "frame": "#2f6f5e", "looks": true, "early": true, "kicker": 1.0, "text": 0.0, "climb": 3.8, "lies": 2.2, "wait": 1.0,
		"look": {"helmet": 0, "fh_shell_on": true, "fh_shell": "#c4562a", "fh_accent_on": true, "fh_accent": "#1d1f22", "fh_stickers": false, "top_style": 0, "top_pattern": 0, "top_a": "#7c8a94", "top_b": "#20262c", "top_fit": 35,
			"bottom_style": 0, "bottom_a": "#4a4439", "bottom_b": "#2f2b24", "gloves": "#1b1b1d", "shoes": "#7d6a4e", "skin": "#8a5a3c", "hair": "#120d0a"}},
	{"id": "phone", "bike": "dh27", "frame": "#c4b23a", "looks": true, "early": false, "kicker": 1.0, "text": 9.0, "climb": 3.1, "lies": 3.4, "wait": 4.0,
		"look": {"helmet": 0, "fh_shell_on": true, "fh_shell": "#26282c", "fh_accent_on": true, "fh_accent": "#2c4f86", "fh_stickers": false, "top_style": 1, "top_pattern": 0, "top_a": "#2c4f86", "top_b": "#16243a", "top_fit": 40,
			"bottom_style": 0, "bottom_a": "#1c1d20", "bottom_b": "#2c4f86", "gloves": "#2c4f86", "shoes": "#e2e0d8", "hair": "#a57b48"}},
	{"id": "kit", "bike": "fr29", "frame": "#8c2f3d", "looks": true, "early": false, "kicker": 1.0, "text": 0.0, "climb": 3.3, "lies": 3.0, "wait": 3.0, "pushes": true,
		"look": {"helmet": 0, "fh_shell_on": true, "fh_shell": "#6e2430", "fh_accent_on": true, "fh_accent": "#e8e6df", "fh_clean": true, "top_style": 1, "top_pattern": 5, "top_a": "#8c2f3d", "top_b": "#1a1a1c", "top_c": "#f2f2ef", "top_fit": 25,
			"bottom_style": 0, "bottom_a": "#1a1a1c", "bottom_b": "#8c2f3d", "gloves": "#1a1a1c", "shoes": "#1a1a1c", "skin": "#c98f6c"}},
]
const HIT := 0.58                  # m between two bikes' middles that's a hit (bars, elbows, knees)
const TALL := 1.35                 # m one can be over the other and still catch him
const HARD := 2.5                  # m/s: slower than this you only lean on each other
const FAR := 260.0                 # m from the Pit: nobody there to see them

signal hit(who: String, speed: float)

var world: CareerWorld
var all: Array[CareerStranger] = []
var _n := 0
var _front_t := 0.0                # s the one at the front has stood there
var _arg := -1
var _awake := true


static func create(w: CareerWorld) -> CareerStrangers:
	var c := CareerStrangers.new()
	c.name = "CareerStrangers"
	c.world = w
	return c


func _ready() -> void:
	var a := OS.get_cmdline_user_args()
	if a.has("--strangers"):
		_arg = int(a[a.find("--strangers") + 1])
	if a.has("--stranger-check"):
		_arg = WHO.size()
		var chk: Node = load("res://scripts/career_stranger_check.gd").new()
		chk.set("crew", self)
		add_child(chk)


func _wanted() -> int:
	return clampi(_arg if _arg >= 0 else int(Career.flag("strangers", 0)), 0, WHO.size())


## Nobody's put in or taken out of the Pit in front of you.
func _unseen() -> bool:
	return world.opening() or _arg >= 0 or world.where().distance_to(Vector3(0.3, world.where().y, 0.0)) > 170.0


func _process(dt: float) -> void:
	var want := _wanted()
	if want != _n and _unseen():
		_fill(want)
	if _n == 0:
		return
	var p := world.where()
	var near := Vector2(p.x, p.z).length() < FAR
	if near != _awake:
		_awake = near
		for s in all:
			s.process_mode = Node.PROCESS_MODE_INHERIT if near else Node.PROCESS_MODE_DISABLED
			s.visible = near
	if near and not world.busy():
		_send(dt)


func _fill(want: int) -> void:
	while all.size() < want:
		var s := CareerStranger.make(world, self, WHO[all.size()])
		add_child(s)
		all.append(s)
	for i in all.size():
		if i < want:
			all[i].queue_up(i)
		else:
			all[i].gone()
	_n = want


## The one at the front goes when he thinks it's his turn.
func _send(dt: float) -> void:
	var front: CareerStranger = null
	for s in all:
		if s.here and s.ready_to_go():
			front = s
	if front == null:
		_front_t = 0.0
		return
	_front_t += dt
	if _front_t < float(front.who["wait"]):
		return
	var j: Array = CareerPit.layout()["jumps"]
	var clear := float(j[0]["end"]) + 8.0 if front.who["early"] else float(j[2]["end"]) + 6.0
	for s in all:
		if s == front or not s.here or s.stage == "push":
			continue
		if s.along() > CareerStranger.FRONT + 0.5 and s.along() < clear and not s.done or s.stage != "" and s.along() < CareerStranger.TURN:
			return
	# you: sat right in his way he waits; further down the line, only if he's one who looks
	var me := world.where()
	var ms := CareerPit.s_of(me)
	var lat := absf(me.x - CareerPit.X)
	if ms > CareerStranger.FRONT - 1.0 and ms < 15.0 and _off_way(front, me) < 1.0:
		return
	if front.who["looks"] and lat < 2.2 and ms > 7.0 and ms < clear:
		return
	_front_t = 0.0
	front.go()


func _off_way(s: CareerStranger, p: Vector3) -> float:
	var best := INF
	for q: Vector3 in (CareerStranger.loop()[0] as PackedVector3Array).slice(0, 30):
		best = minf(best, Vector2(q.x - p.x, q.z - p.z).length())
	return best


## How far this one may go before he has to have stopped: behind whoever's ahead of him, and you.
func room(me: CareerStranger) -> float:
	var out := INF
	var s := me._s
	for o in all:
		if o == me or not o.here or o.stage == "push":
			continue
		var at := o._x.origin
		var i := _ahead(me, at, 1.0)
		if i >= 0:
			out = minf(out, me._len[i] - s - CareerStranger.GAP + o.speed * 0.45)
	# you, stopped or down: if he looks, and there's no lip hiding you
	var you := world.where()
	var v := 0.0 if world.foot.active or world.bike.is_crashed else world.bike.linear_velocity.length()
	var climbing := me.along() > CareerStranger.TURN - 6.0
	if (me.who["looks"] or climbing) and (v < 2.0 or climbing):
		var i := _ahead(me, you, 1.0)
		if i >= 0 and _sees(me, you):
			out = minf(out, me._len[i] - s - CareerStranger.GAP + v * 1.2)
	return maxf(out, 0.0)


## The point of his way, up to 32 m ahead of him, that `p` is standing on (-1: it's not in his way).
func _ahead(me: CareerStranger, p: Vector3, wide: float) -> int:
	if absf(p.x - me._x.origin.x) > 33.0 or absf(p.z - me._x.origin.z) > 33.0:
		return -1
	var best := -1
	var bd := wide * wide
	var i := me._at(me._s) + 1
	while i < me._pts.size() and me._len[i] - me._s < 32.0:
		var d := Vector2(me._pts[i].x - p.x, me._pts[i].z - p.z).length_squared()
		if d < bd:
			bd = d
			best = i
		i += 1
	return best


## Is another of them riding down at the one who's pushing?
func coming(me: CareerStranger) -> bool:
	for o in all:
		if o != me and o.here and o.stage == "" and o.along() < me.along() and o.along() > me.along() - 38.0 and o.along() > 6.0 and o.speed > 2.0:
			return true
	return false


func _sees(me: CareerStranger, p: Vector3) -> bool:
	var a := me._x.origin + Vector3.UP * 1.1
	var b := p + Vector3.UP * 0.5
	for k in range(1, 9):
		var q := a.lerp(b, k / 9.0)
		if world.terrain.get_height(q.x, q.z) > q.y:
			return false
	return true


# ------------------------------------------------------------------ running into them

func _physics_process(_dt: float) -> void:
	if _n == 0 or not _awake or world.busy() or world.foot.active:
		return
	var bike := world.bike
	if bike.is_crashed:
		return
	var b := bike.global_transform
	var a0 := b * Vector3(0, 0, 0.55)
	var a1 := b * Vector3(0, 0, -0.55)
	for s in all:
		if not s.here or not (s.riding or s.stage == "push") or s._x.origin.distance_squared_to(b.origin) > 9.0:
			continue
		var c := Geometry3D.get_closest_points_between_segments(_flat(a0), _flat(a1), _flat(s._x * Vector3(0, 0, 0.55)), _flat(s._x * Vector3(0, 0, -0.55)))
		var n := c[1] - c[0]
		if n.length() > HIT or absf(s._x.origin.y - b.origin.y) > TALL:
			continue
		if n.length() < 0.02:
			n = _flat(s._x.origin - b.origin)
		n = n.normalized() if n.length() > 0.01 else b.basis.x
		_meet(s, n)


static func _flat(p: Vector3) -> Vector3:
	return Vector3(p.x, 0.0, p.z)


## You and him, touching; n is from you to him.
func _meet(s: CareerStranger, n: Vector3) -> void:
	var bike := world.bike
	var his := -s._x.basis.z * s.speed + Vector3.UP * (s._vy if s._air else 0.0)
	var rel := bike.linear_velocity - his
	var into := rel.dot(n)
	if rel.length() < HARD:                          # leaning on each other: you don't go through him
		if into > 0.0:
			bike.linear_velocity -= n * into
		bike.linear_velocity -= n * 0.02
		return
	# two about the same weight: they share the speed between them, and rub along each other
	var j := n * maxf(into, 0.0) * 0.58 + (rel - n * into) * 0.22
	var spin := n.cross(Vector3.UP) * clampf(rel.length() * 0.35, 0.5, 3.0)
	bike.linear_velocity += Vector3.UP * 0.5 - j
	bike.angular_velocity += spin
	s.knock(his + j + Vector3.UP * 0.5, -spin)
	bike._do_crash.call_deferred("Ran into somebody")
	hit.emit(str(s.who["id"]), rel.length())
	Career.event("hit_stranger", {"who": s.who["id"], "speed": rel.length()})
