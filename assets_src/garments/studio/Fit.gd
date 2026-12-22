extends Node3D
const FABRIC = preload("res://Fabric.gdshader")
const TOPS = ["None","Tee","Hoodie"]
const BOTTOMS = ["None","Shorts","Trail_Pants","Ride_Pants"]
const FEET = ["None","Flat_Shoes","MX_Boots"]
const ITEMS = ["Tee","Hoodie","Ride_Pants","Trail_Pants","Shorts","Flat_Shoes","MX_Boots"]
var rider: Node3D
var bones: Skeleton3D
var body: MeshInstance3D
var clothes := {}
var originals := {}
var fabrics: Array[ShaderMaterial] = []
var panel: VBoxContainer
var top: OptionButton
var bottom: OptionButton
var shoes: OptionButton
var item: OptionButton
var speed: HSlider
var mask: CheckBox
var turn: HSlider
var reading: Label
var pose: CheckBox
var cam: Camera3D
var mode: OptionButton
var brush: HSlider
var out: Label
var tools: VBoxContainer
var outfit: VBoxContainer
var history := {}
var brush_label: Label
var pitch: HSlider
var zoom_factor := 1.0
var points: CheckBox
var markers: MultiMeshInstance3D
var drawn: Mesh

func _ready():
 rider = load("res://Loam_Core.glb").instantiate()
 add_child(rider)
 bones = rider.find_children("*","Skeleton3D",true,false)[0]
 body = rider.find_children("*","MeshInstance3D",true,false)[0]
 for key in ITEMS:
  attach(key)
  originals[key] = clothes[key].mesh
  restore(key)
 cam = Camera3D.new()
 add_child(cam)
 cam.projection = Camera3D.PROJECTION_ORTHOGONAL
 var env := Environment.new()
 env.background_mode = Environment.BG_COLOR
 env.background_color = Color("414a52")
 env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
 env.ambient_light_color = Color.WHITE
 env.ambient_light_energy = 0.62
 cam.environment = env
 for angle in [145,-40]:
  var light := DirectionalLight3D.new()
  add_child(light)
  light.rotation_degrees = Vector3(-38,angle,0)
  light.light_energy = 1.35
 var box := PanelContainer.new()
 add_child(box)
 box.position = Vector2(18,18)
 box.custom_minimum_size.x = 280
 var margin := MarginContainer.new()
 box.add_child(margin)
 for side in ["top","left","bottom","right"]:
  margin.add_theme_constant_override("margin_"+side,16)
 panel = VBoxContainer.new()
 margin.add_child(panel)
 panel.add_theme_constant_override("separation",7)
 label("LOAM   /   STUDIO").add_theme_font_size_override("font_size",22)
 mode = menu(["Outfit","Isolate item","Edit anchors"])
 var root := panel
 outfit = VBoxContainer.new()
 root.add_child(outfit)
 panel = outfit
 label("Top")
 top = menu(TOPS)
 label("Bottom")
 bottom = menu(BOTTOMS)
 bottom.select(3)
 label("Footwear")
 shoes = menu(FEET)
 pose = CheckBox.new()
 pose.text = "Riding pose"
 panel.add_child(pose)
 panel = root
 item = menu(ITEMS)
 item.select(0)
 item.item_selected.connect(func(_index): zoom_factor=1.0;out.text="")
 mode.item_selected.connect(func(_index): zoom_factor=1.0;out.text="")
 label("Rotate   /   tilt")
 turn = slider(-180,180,22)
 pitch = slider(-72,72,8)
 reading = label("")
 speed = slider(0,30,10)
 mask = CheckBox.new()
 mask.text = "Show anchor weights"
 panel.add_child(mask)
 label("Blue   Free     /     Red   Fixed")
 tools = VBoxContainer.new()
 panel.add_child(tools)
 panel = tools
 points=CheckBox.new()
 points.text="Mark fixed vertices"
 points.button_pressed=true
 panel.add_child(points)
 markers=MultiMeshInstance3D.new()
 bones.add_child(markers)
 label("Left click to pin\nRight click to release")
 brush_label = label("")
 brush = slider(15,120,52)
 button("Undo last edit",undo)
 button("Restore original weights",reset_item)
 button("Save weights locally",store_item)
 panel = root
 label("Scroll to zoom")
 out = label("")
 out.custom_minimum_size.x = 243
 out.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
 refresh()

func button(t:String, action:Callable):
 var b := Button.new()
 panel.add_child(b)
 b.text = t
 b.pressed.connect(action)

func attach(item: String):
 var src: Node3D = load("res://Garments/"+item+".glb").instantiate()
 add_child(src)
 var mesh: MeshInstance3D = src.find_children("*","MeshInstance3D",true,false)[0]
 mesh.reparent(bones,true)
 mesh.skeleton = mesh.get_path_to(bones)
 clothes[item] = mesh
 for i in mesh.mesh.get_surface_count():
  var mat := ShaderMaterial.new()
  mat.shader = FABRIC
  var base: StandardMaterial3D = mesh.mesh.surface_get_material(i)
  mat.set_shader_parameter("dye",base.albedo_color)
  mat.set_shader_parameter("compliance",0.0 if item in FEET else (0.42 if item=="Ride_Pants" else 1.0))
  mesh.set_surface_override_material(i,mat)
  fabrics.append(mat)
 src.queue_free()

func label(t: String) -> Label:
 var l := Label.new()
 l.text = t
 panel.add_child(l)
 return l

func menu(items: Array) -> OptionButton:
 var opt := OptionButton.new()
 for k in items: opt.add_item(k.replace("_"," "))
 opt.select(1)
 panel.add_child(opt)
 return opt

func slider(lo:float,hi:float,start:float) -> HSlider:
 var result := HSlider.new()
 result.min_value = lo
 result.max_value = hi
 result.value = start
 panel.add_child(result)
 return result

func current() -> String:
 return ITEMS[item.selected]

func refresh():
 var solo := mode.selected!=0
 var edit := mode.selected==2
 item.visible=solo
 tools.visible=edit
 markers.visible=edit and points.button_pressed
 if markers.visible and drawn!=clothes[current()].mesh:draw_fixed()
 outfit.visible=not solo
 body.visible=not solo
 mask.visible=not edit
 speed.visible=not edit
 for k in clothes:
  clothes[k].visible = (k==current()) if solo else (k in [TOPS[top.selected],BOTTOMS[bottom.selected],FEET[shoes.selected]])
 var bounds:AABB = clothes[current()].mesh.get_aabb() if solo else AABB(Vector3(-0.3,0,-0.4),Vector3(.6,1.84,.8))
 var center := bounds.get_center()
 var span := maxf(bounds.size.y,Vector2(bounds.size.x,bounds.size.z).length())
 cam.size = span * (1.34 if solo else 1.13) * zoom_factor
 rider.rotation.y = deg_to_rad(turn.value)
 var focus := rider.global_transform * center
 var offset := Vector3.RIGHT * cam.size * .20
 cam.position = focus + offset + Vector3(0,0,-4).rotated(Vector3.RIGHT,deg_to_rad(pitch.value))
 cam.look_at(focus+offset,Vector3.UP)
 reading.text = "Wind paused while editing" if edit else "Air speed   %d m/s" % speed.value
 brush_label.text = "Brush radius   %d mm" % brush.value
 for m in fabrics:
  m.set_shader_parameter("air_speed",0.0 if edit else speed.value)
  m.set_shader_parameter("show_anchors",edit or mask.button_pressed)
 bones.reset_bone_poses()
 if pose.button_pressed and not solo:
  bend("spine",36)
  bend("head",-27)
  for side in ["_l","_r"]:
   bend("ua"+side,-61)
   bend("fa"+side,-42)
   bend("th"+side,-51)
   bend("sh"+side,77)
   bend("foot"+side,-26)

func bend(key: String, degrees:float):
 var i := bones.find_bone(key)
 var tr := bones.get_bone_global_pose(i)
 tr.basis = Basis(Vector3.RIGHT,deg_to_rad(-degrees))*tr.basis
 bones.set_bone_global_pose(i,tr)

func _process(_delta):
 refresh()

func _unhandled_input(e:InputEvent):
 if not (e is InputEventMouseButton and e.pressed):return
 if e.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
  zoom_factor=clampf(zoom_factor*(.9 if e.button_index==MOUSE_BUTTON_WHEEL_UP else 1.11),.38,1.65)
  refresh()
 elif mode.selected==2 and e.button_index in [MOUSE_BUTTON_LEFT,MOUSE_BUTTON_RIGHT]:
  paint(e.position,e.button_index==MOUSE_BUTTON_LEFT)

func paint(pixel:Vector2,lock:bool):
 var key := current()
 var ob:MeshInstance3D=clothes[key]
 var ray := ob.to_local(cam.project_ray_origin(pixel))
 var dir := ob.global_transform.basis.inverse()*cam.project_ray_normal(pixel)
 var nearest := INF
 var hit := Vector3.ZERO
 for i in ob.mesh.get_surface_count():
  var a := ob.mesh.surface_get_arrays(i)
  var v:PackedVector3Array=a[Mesh.ARRAY_VERTEX]
  var f:PackedInt32Array=a[Mesh.ARRAY_INDEX]
  for j in range(0,f.size(),3):
   var q=Geometry3D.ray_intersects_triangle(ray,dir,v[f[j]],v[f[j+1]],v[f[j+2]])
   if q!=null and ray.distance_to(q)<nearest:
    nearest=ray.distance_to(q)
    hit=q
 if nearest==INF:
  out.text="Click on the garment."
  return
 var maps := weights(key)
 var count := 0
 for i in ob.mesh.get_surface_count():
  var v:PackedVector3Array=ob.mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]
  for j in v.size():
   var d := v[j].distance_to(hit)*1000.0/brush.value
   if d<1.0:
    maps[i][j]=lerpf(maps[i][j],1.0 if lock else 0.0,1.0-smoothstep(.55,1.0,d))
    count+=1
 if count>0:
  history[key]=ob.mesh
  apply_maps(key,maps)
 out.text="%d vertices in brush. Save to keep." % count if count else "Increase brush size."

func weights(key:String)->Array:
 var mesh:Mesh=clothes[key].mesh
 var data: Array=[]
 for i in mesh.get_surface_count():
  var row: Array=[]
  for c in mesh.surface_get_arrays(i)[Mesh.ARRAY_COLOR]:
   row.append(c.a)
  data.append(row)
 return data

func apply_maps(key:String,data:Array):
 var ob:MeshInstance3D=clothes[key]
 var src:Mesh=originals[key]
 if data.size()!=src.get_surface_count():return
 var result := ArrayMesh.new()
 var mats := []
 for i in src.get_surface_count():
  var a := src.surface_get_arrays(i)
  var colors:PackedColorArray=a[Mesh.ARRAY_COLOR]
  if not data[i] is Array or data[i].size()!=colors.size():return
  for j in colors.size():
   colors[j].a=clampf(float(data[i][j]),0,1)
  a[Mesh.ARRAY_COLOR]=colors
  result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,a)
  result.surface_set_material(i,src.surface_get_material(i))
  mats.append(ob.get_surface_override_material(i))
 ob.mesh=result
 for i in mats.size():ob.set_surface_override_material(i,mats[i])

func undo():
 var k := current()
 if history.has(k):
  clothes[k].mesh=history[k]
  history.erase(k)
  out.text="Undone. Save to keep."

func reset_item():
 var k := current()
 history[k]=clothes[k].mesh
 clothes[k].mesh=originals[k]
 out.text="Original weights. Save to keep."

func store_item():
 var k := current()
 var file := FileAccess.open("user://"+k+".json",FileAccess.WRITE)
 if file:
  file.store_string(JSON.stringify(weights(k)))
  file.close()
  out.text="Saved to user://"+k+".json"
 else:out.text="Could not save weights."

func restore(key:String):
 var path := "user://"+key+".json"
 if FileAccess.file_exists(path):
  var data=JSON.parse_string(FileAccess.get_file_as_string(path))
  if data is Array:apply_maps(key,data)

func draw_fixed():
 var ob:MeshInstance3D=clothes[current()]
 drawn=ob.mesh
 markers.transform=ob.transform
 var pts:=PackedVector3Array()
 for i in drawn.get_surface_count():
  var a := drawn.surface_get_arrays(i)
  for j in a[Mesh.ARRAY_VERTEX].size():
   if a[Mesh.ARRAY_COLOR][j].a>=0.98:
    pts.append(a[Mesh.ARRAY_VERTEX][j])
 var inst:=MultiMesh.new()
 inst.transform_format=MultiMesh.TRANSFORM_3D
 var ball:=SphereMesh.new()
 ball.radius=clampf(drawn.get_aabb().size.length()*.003,0.0016,0.003)
 ball.height=2*ball.radius
 ball.radial_segments=6
 ball.rings=3
 var ink:=StandardMaterial3D.new()
 ink.shading_mode=BaseMaterial3D.SHADING_MODE_UNSHADED
 ink.albedo_color=Color("ffefac")
 ball.material=ink
 inst.mesh=ball
 inst.instance_count=pts.size()
 for i in pts.size():
  inst.set_instance_transform(i,Transform3D(Basis.IDENTITY,pts[i]))
 markers.multimesh=inst
