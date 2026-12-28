extends RefCounted
## Trail half shell in metres around the same head centre as the full face.
static var cached: ArrayMesh
var tool := SurfaceTool.new()

func quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3, tone: float) -> void:
	var n := (c-a).cross(b-a).normalized()
	var reverse := n.dot(a) < 0
	if reverse: n = -n
	for p: Vector3 in ([a,c,b,a,d,c] if reverse else [a,b,c,a,c,d]):
		var smooth_n := (p / Vector3(0.01346,0.01877,0.02074)).normalized()
		tool.set_normal(n.lerp(smooth_n,0.24).normalized() if tone == 1.0 else n)
		tool.set_uv(Vector2(tone,0))
		tool.add_vertex(p)

# Circumferential stations, front to rear. Metres at rim, break
# line, shoulder and crown. The rim rises over the ear independently.
func point(i: int,j: int) -> Vector3:
	var t := i/48.0
	# Broad planar facets with shared edges at the temple and rear cage.
	var lo := floorf(i/4.0)*PI/12.0
	var hi := lo+PI/12.0
	var axis := Vector2.from_angle(lo).lerp(Vector2.from_angle(hi),float(i%4)/4.0)
	var a := PI*t
	var lip := 0.041-0.036*smoothstep(0.13,0.42,t)
	lip += 0.008*smoothstep(0.43,0.49,t)-0.073*smoothstep(0.55,0.65,t)
	lip += 0.019*smoothstep(0.71,0.96,t)
	var belt := 0.054-0.014*sin(a)+0.008*smoothstep(0.57,0.91,t)
	var shoulder := 0.095+0.009*smoothstep(0.38,0.84,t)
	var y := 0.0
	var r := 0.0
	if j<=6:
		var u := j/6.0
		y=lerpf(lip,belt,u)
		r=lerpf(0.96,1.0,u)
	elif j<=12:
		var u := (j-6)/6.0
		y=lerpf(belt,shoulder,u)
		r=lerpf(1.0,0.855,u)
	else:
		var u := (j-12)/10.0
		y=lerpf(shoulder,0.132,minf(2.15*u,0.81+0.19*u))
		r=0.855*(1.0-u)
	# Square the flanks, taper the back below the retention cage.
	var x := 0.113*axis.y*(1.0+0.083*axis.x*axis.x)
	var z := -0.133*axis.x*(1.0+0.075*axis.y*axis.y)
	if j<6 and t>0.56:
		r-=0.075*(1.0-j/6.0)*smoothstep(0.56,0.72,t)
	if j==6: r-=0.006
	return Vector3(x*r,y,z*r+0.005)

func vent(i: int,j: int) -> bool:
	if j in [2,3] and i>=4 and i<14: return true
	if j>=7 and j<11 and (i<2 or i in [5,6,7,10,11,12]): return true
	if j>=6 and j<10 and i>=17 and i<22: return true
	if j>=11 and j<14 and i>=15 and i<21: return true
	if j>=14 and j<19 and (i in [5,6,7,8] or i in [25,26,27,28]): return true
	if i>=33 and i<41 and (j in [3,4] or (j>=8 and j<12)): return true
	return i>=44 and j>=9 and j<12

func peak(i: int,j: int) -> Vector3:
	var u := i/20.0
	var t := j/12.0
	# Follow the marked ridge above the brow vents, then wrap down to the mounting points at the temples.
	var row := 12.5-0.65*u*u-5.85*pow(u,7.0)
	var base := floori(row)
	var root := point(i,base).lerp(point(i,base+1),row-base)
	var front := -0.211+0.011*u*u+0.153*pow(u,7.0)
	var tip := Vector3(0.113*u,0.075-0.009*u*u-0.018*pow(u,6.0),front)
	return root.lerp(tip,t)+Vector3(0.005*u,0.002,0.0)*sin(PI*t)

func slot(i:int,j:int) -> bool:
	return (i<2 or i in [6,7,8,9] or i in [14,15,16]) and j>=2 and j<9

func build() -> ArrayMesh:
	if cached: return cached
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for s in [-1,1]:
		var mirror := Vector3(s,1,1)
		for i in 48:
			for j in 22:
				var p := [point(i,j),point(i+1,j),point(i+1,j+1),point(i,j+1)]
				var hole := vent(i,j)
				var cage := i>=32 and j<12 and (j>=3 or (j==2 and i<42))
				var k := 0.85 if hole else 1.0
				var tone := 0.07 if hole else (0.31 if cage else 1.0)
				quad(p[0]*mirror*k,p[1]*mirror*k,p[2]*mirror*k,p[3]*mirror*k,tone)
				var walls := [j==0 or not vent(i,j-1),i<47 and not vent(i+1,j),not vent(i,j+1),i>0 and not vent(i-1,j)]
				for n in 4:
					if (hole and walls[n]) or (n==0 and j==0):
						var a: Vector3 = p[n]*mirror
						var b: Vector3 = p[(n+1)%4]*mirror
						quad(a,b,b*0.97,a*0.97,0.39 if cage else 0.88)
						quad(a*0.97,b*0.97,b*0.85,a*0.85,0.17)
		for i in 20:
			for j in 12:
				if slot(i,j): continue
				var a := peak(i,j)*mirror
				var b := peak(i+1,j)*mirror
				var c := peak(i+1,j+1)*mirror
				var d := peak(i,j+1)*mirror
				var h := Vector3.DOWN*lerpf(0.004,0.014,pow(i/19.0,4))
				quad(a,b,c,d,0.94)
				quad(a+h,b+h,c+h,d+h,0.73)
				if j==11 or slot(i,j+1): quad(d,c,c+h,d+h,0.9)
				if i==19 or slot(i+1,j): quad(b,c,c+h,b+h,0.9)
				if j==0 or slot(i,j-1): quad(a,b,b+h,a+h,0.82)
				if i>0 and slot(i-1,j): quad(a,d,d+h,a+h,0.82)
		# Two webbing arms meet below each ear and tuck under the jaw.
		var join := Vector3(0.081,-0.074,-0.005)*mirror
		for offset in [-0.010,0.010]:
			var buckle := join+Vector3(0.003*s,offset,0)
			var w := Vector3(0,0,0.013)
			var h := Vector3(0,0.003,0)
			quad(buckle-w-h,buckle+w-h,buckle+w+h,buckle-w+h,0.24)
		for start: Vector3 in [Vector3(0.102,0.033,-0.044),Vector3(0.091,-0.039,0.074)]:
			var w := Vector3(0,0,0.007)
			quad(start*mirror-w,start*mirror+w,join+w,join-w,0.12)
		var prev := join
		for p: Vector3 in [Vector3(0.059,-0.103,-0.035),Vector3(0.032,-0.113,-0.049),Vector3(0,-0.114,-0.049)]:
			var w := Vector3(0,0,0.009)
			quad(prev-w,prev+w,p*mirror+w,p*mirror-w,0.12)
			prev = p*mirror
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://scripts/trail_helmet.gdshader")
	tool.set_material(mat)
	cached = tool.commit()
	return cached
