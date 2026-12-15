extends SceneTree
## C-850 review pictures (owner C-850#55: no base, the buildings fill the parcel): the four parcels the card asks for (a
## long strip, a square, a wide flat one, a 1 : 3 one with one house), each put together twice with the C-313 parts in
## assets/dynamic_farm/map_miniatures/ and seen from one camera: before, as C-355 laid them (the tier's base stretched over
## the parcel, each building grown up to 5 times and 10 m about its own cells, on the base's deck; that code is copied
## below), and after, exactly as parcel_miniatures.gd sends them now (no base, fill()). Godot's renderer, NOT Mapbox and
## not a phone: what it shows is where each part lands and how large. The pale green square is the parcel.
##   <group>.png     before | after, the same camera tilted 60° looking north (the map only tilts towards north)
##   <group>_top.png before | after straight down, north up
##   fill.json       the parts as sent, per group and side
##   godot --path <project> --resolution 800x900 --script res://tools/dev/dynamic_farm/map_miniature_fill.gd -- <empty out dir>
const Minis := preload("res://modules/dynamic_farm/map/parcel_miniatures.gd")
const KIT := "res://assets/dynamic_farm/map_miniatures/%s.glb"
## [base in cells (0.5 m), [type, footprint middle x, y, turn]…]: the same four as tests/dynamic_farm/test_parcel_miniatures.gd.
const GROUPS := {
	"long": [[0.0, 0.0, 20.0, 60.0], [["cottage", 10.5, 5.5, 0], ["coop", 9.5, 20.5, 0], ["barn", 10.0, 36.5, 1], ["sheep_pen", 10.0, 52.0, 0]]],
	"square": [[0.0, 0.0, 40.0, 40.0], [["cottage", 8.5, 8.5, 0], ["coop", 28.5, 8.5, 0], ["barn", 12.5, 30.0, 0], ["sheep_pen", 30.0, 30.0, 0]]],
	"wide": [[0.0, 0.0, 60.0, 20.0], [["cottage", 6.5, 10.5, 0], ["barn", 28.0, 10.5, 1], ["sheep_pen", 50.0, 10.0, 0]]],
	"single": [[0.0, 0.0, 20.0, 60.0], [["cottage", 10.5, 30.5, 0]]],
}
const CELL := 0.5
const ORIGIN := [550000.0, 4180000.0]
const PITCH := 60.0
var out := ""
var world: Node3D
var camera: Camera3D

func _initialize() -> void: _run.call_deferred()

func _run() -> void:
	out = OS.get_cmdline_user_args()[0]
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(800, 900)
	world = Node3D.new(); root.add_child(world)
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color("#F3EFE6")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.5
	world.add_child(env)
	var sun := DirectionalLight3D.new(); sun.light_energy = 0.65; sun.rotation_degrees = Vector3(-50, 210, 0); world.add_child(sun)
	camera = Camera3D.new(); world.add_child(camera)
	var report := {}
	for name in GROUPS:
		var base: Array = GROUPS[name][0]
		var frame := {"origin": ORIGIN, "rotation": 0.0, "cell": CELL, "box": base, "rects": [base]}
		var mini := {"tier": 3, "buildings": GROUPS[name][1]}
		var sides := {"before": before(mini, frame), "after": Minis.parts(mini, frame)}
		report[name] = sides
		var size := Vector2(base[2] - base[0], base[3] - base[1]) * CELL
		var tilted: Array = []
		var top: Array = []
		for side in sides:
			var group := _assemble(sides[side], side == "after")
			var ground := _ground(size)
			var reach := maxf(size.x, size.y)
			camera.projection = Camera3D.PROJECTION_PERSPECTIVE; camera.fov = 40
			camera.position = Vector3(0, cos(deg_to_rad(PITCH)), sin(deg_to_rad(PITCH))) * reach * 2.0
			camera.look_at(Vector3.ZERO)
			tilted.append(await _shot())
			camera.projection = Camera3D.PROJECTION_ORTHOGONAL; camera.size = reach * 1.15
			camera.position = Vector3(0, 80, 0); camera.rotation_degrees = Vector3(-90, 0, 0)
			top.append(await _shot())
			group.free(); ground.free()
		_pair(tilted).save_png(out.path_join("%s.png" % name))
		_pair(top).save_png(out.path_join("%s_top.png" % name))
	var file := FileAccess.open(out.path_join("fill.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify(report, "  ", false, true))
	file.close()
	print("MAP_MINIATURE_FILL ", out)
	quit(0)

## C-355's parts (base_rects(), then each building grown up to building_scale 5 and max_building_m 10 about its own cells,
## on the base's deck at 0.5 × its short side's stretch), as shipped before C-850.
static func before(mini: Dictionary, frame: Dictionary) -> Array:
	var feet := Minis.footprints(mini)
	var bases := Minis.base_rects(frame, feet)
	var parts: Array = []
	var decks: Array = []
	for box in bases:
		var w: float = (box[2] - box[0]) * CELL
		var d: float = (box[3] - box[1]) * CELL
		var short := minf(w, d) / Minis.BASE_UNITS
		parts.append([Minis.BASES[int(mini.tier) - 1]] + Minis._place(frame, (box[0] + box[2]) * 0.5, (box[1] + box[3]) * 0.5, 0 if w >= d else 1)
			+ [[maxf(w, d) / Minis.BASE_UNITS, short, short], 0.0])
		decks.append(0.5 * short)
	var out: Array = []
	for f in feet:
		var on := -1
		for k in bases.size():
			if Minis._inside(f[1], bases[k]): on = k; break
		out.append([f[1], 1.0, on])
	var order: Array = range(feet.size()).filter(func(i): return feet[i][0] == "cottage")
	order += range(feet.size()).filter(func(i): return feet[i][0] != "cottage")
	for i in order:
		if out[i][2] < 0: continue
		var foot: Array = feet[i][1]
		var s := minf(5.0, 10.0 / CELL / maxf(foot[2] - foot[0], foot[3] - foot[1]))
		while s > 1.0 + Minis.EPS:
			var r := _widen(foot, s, bases[out[i][2]])
			if not r.is_empty() and range(out.size()).all(func(j): return j == i or not Minis._overlap(r, out[j][0])):
				out[i] = [r, s, out[i][2]]; break
			s -= 0.25
	for i in feet.size():
		var r: Array = out[i][0]
		parts.append([feet[i][0]] + Minis._place(frame, (r[0] + r[2]) * 0.5, (r[1] + r[3]) * 0.5, feet[i][2])
			+ [[CELL * out[i][1], CELL * out[i][1], CELL * out[i][1]], decks[out[i][2]] if out[i][2] >= 0 else 0.0])
	return parts

static func _widen(rect: Array, s: float, base: Array) -> Array:
	var w: float = (rect[2] - rect[0]) * s
	var h: float = (rect[3] - rect[1]) * s
	if w > base[2] - base[0] + Minis.EPS or h > base[3] - base[1] + Minis.EPS: return []
	var x0 := clampf((rect[0] + rect[2] - w) * 0.5, base[0], base[2] - w)
	var y0 := clampf((rect[1] + rect[3] - h) * 0.5, base[1], base[3] - h)
	return [x0, y0, x0 + w, y0 + h]

## Local metres east (x) and south (+z) of grid point (0, 0) for a part's lng/lat.
static func _local(lng: float, lat: float, middle: PackedFloat64Array) -> Vector3:
	return Vector3((lng - middle[0]) * 111319.49 * cos(deg_to_rad(middle[1])), 0.0, -(lat - middle[1]) * 110996.0)

## The parts placed the way docs/plans/C-314.md reads Mapbox's model transform; `drawn_only` leaves out what native no
## longer draws (the bases, ParcelPayload.UNDRAWN_MINIATURES).
func _assemble(parts: Array, drawn_only: bool) -> Node3D:
	var group := Node3D.new(); world.add_child(group)
	var middle := _middle()
	for part in parts:
		if drawn_only and part[0] in Minis.BASES: continue
		var model: Node3D = (load(KIT % part[0]) as PackedScene).instantiate()
		var holder := Node3D.new(); holder.add_child(model); group.add_child(holder)
		holder.position = _local(part[1], part[2], middle) + Vector3(0, part[5], 0)
		holder.rotation.y = -deg_to_rad(part[3]) # Mapbox model-rotation z: clockwise seen from above.
		model.scale = Vector3(part[4][0], part[4][2], part[4][1])
	return group

func _middle() -> PackedFloat64Array:
	return PackedFloat64Array(Minis._place({"origin": ORIGIN, "rotation": 0.0, "cell": CELL}, 0.0, 0.0, 0).slice(0, 2))

## The parcel (the base's rectangle) as a flat pale green square, its south-west corner at grid (0, 0).
func _ground(size: Vector2) -> Node3D:
	var plane := MeshInstance3D.new(); plane.mesh = PlaneMesh.new(); plane.mesh.size = size
	var mat := StandardMaterial3D.new(); mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mat.albedo_color = Color("#BFDDB4")
	plane.material_override = mat
	plane.position = Vector3(size.x * 0.5, -0.01, -size.y * 0.5)
	world.add_child(plane)
	return plane

func _shot() -> Image:
	# Every group is framed on its own middle: the camera looks at the parcel's centre, not grid (0, 0).
	var base := camera.position
	var centre := Vector3.ZERO
	for child in world.get_children():
		if child is MeshInstance3D: centre = child.position
	camera.position = base + Vector3(centre.x, 0, centre.z)
	for i in 6: await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	camera.position = base
	return img

## Two shots side by side with a thin gap: before on the left, after on the right.
static func _pair(shots: Array) -> Image:
	var a: Image = shots[0]
	var img := Image.create(a.get_width() * 2 + 8, a.get_height(), false, a.get_format())
	img.fill(Color.WHITE)
	img.blit_rect(a, Rect2i(Vector2i.ZERO, a.get_size()), Vector2i.ZERO)
	img.blit_rect(shots[1], Rect2i(Vector2i.ZERO, a.get_size()), Vector2i(a.get_width() + 8, 0))
	return img
