extends SceneTree
## C-314 review pictures: a real farm (the r8 dataset's farms/<id>.json) with a sample C-312 mini, put together by
## parcel_miniatures.gd exactly as sent to the native layer and placed here the way docs/plans/C-314.md reads Mapbox's
## model transform (yaw clockwise from above, scale [x, model z, model y], lift up). The C-313 parts, Godot's renderer:
## NOT Mapbox and not a phone. What it shows is where each part lands and how it turns against the farm's cells.
##   01_tilted.png  the parcel at a tilted map-like view, tier 3 base, cottage, coop, barn (turned), sheep pen
##   02_top.png     straight down, north up: the farm's core cells (thin green) and each building's footprint (red) under
##                  the parts; the parts must sit on their footprints (C-355: grown up to building_scale) and the base on
##                  core cells only (tools/dev/dynamic_farm/map_miniature_plan.gd draws the bases on irregular parcels)
##   03_tiers.png   the same parcel's three bases side by side (tier 1, 2, 3), no buildings
##   parts.json     the parts as sent (model, lng, lat, yaw, scale, lift)
##   curl -o farm.json https://oss2.sensenjoy.cn/sensen/dynamicfarm/data/r8-ce232c99c9c8/farms/p-0132028.json
##   xvfb-run -a godot --path <project> --rendering-driver opengl3 --resolution 1080x1080 \
##     --script res://tools/dev/dynamic_farm/map_miniature_shots.gd -- <farm.json> <empty out dir>
const Minis := preload("res://modules/dynamic_farm/map/parcel_miniatures.gd")
const KIT := "res://assets/dynamic_farm/map_miniatures/%s.glb"
## A sample yard on p-0132028's core (x 10–64 × y 10–105 cells): [type, footprint middle x, y, turn, width, depth].
const YARD := [["cottage", 20.5, 30.5, 0, 3, 3], ["coop", 38.5, 26.5, 0, 7, 5], ["barn", 26.0, 62.5, 1, 11, 6],
	["sheep_pen", 22.0, 86.0, 2, 6, 6]]
var out := ""
var world: Node3D
var camera: Camera3D

func _initialize() -> void: _run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var farm: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	out = args[1]
	DirAccess.make_dir_recursive_absolute(out)
	root.size = Vector2i(1080, 1080)
	var frame := Minis.frame(farm, str(farm.block_id), str(farm.dataset_version))
	var mini := {"tier": 3, "buildings": YARD.map(func(b): return [b[0], b[1], b[2], b[3]])}
	var parts := Minis.parts(mini, frame)
	var file := FileAccess.open(out.path_join("parts.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"block_id": farm.block_id, "frame": frame, "mini": mini, "parts": parts}, "  ", false, true))
	file.close()
	world = Node3D.new(); root.add_child(world)
	var env := WorldEnvironment.new(); env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color("#F3EFE6")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = 0.5
	world.add_child(env)
	var sun := DirectionalLight3D.new(); sun.light_energy = 0.65; sun.rotation_degrees = Vector3(-50, 210, 0); world.add_child(sun)
	camera = Camera3D.new(); world.add_child(camera)
	var origin: Array = parts[0]
	var group := _assemble(parts, origin)
	_cells(farm, frame, origin)
	_footprints(frame, origin, parts[parts.size() - YARD.size()][5])
	camera.position = Vector3(-30, 38, 48); camera.look_at(Vector3(0, 0, 0)); camera.fov = 40
	await _shot("01_tilted.png")
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL; camera.size = 62
	camera.position = Vector3(0, 80, 0); camera.rotation_degrees = Vector3(-90, 0, 0)
	await _shot("02_top.png")
	group.queue_free()
	for n in world.get_children(): if n.name.begins_with("Cells") or n.name.begins_with("Foot"): n.queue_free()
	for tier in 3:
		var base := Minis.parts({"tier": tier + 1, "buildings": []}, frame)
		var moved: Array = base[0].duplicate(); moved[1] = origin[1] + (tier - 1) * 0.0007
		_assemble([moved], origin)
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.position = Vector3(0, 150, 165); camera.look_at(Vector3(0, 0, 0)); camera.fov = 45
	await _shot("03_tiers.png")
	print("MAP_MINIATURE_SHOTS ", out)
	quit(0)

## Local metres east (x) and south (+z) of `origin` for a part's lng/lat.
static func _local(origin: Array, lng: float, lat: float) -> Vector3:
	return Vector3((lng - origin[1]) * 111319.49 * cos(deg_to_rad(origin[2])), 0.0, -(lat - origin[2]) * 110996.0)

func _assemble(parts: Array, origin: Array) -> Node3D:
	var group := Node3D.new(); group.name = "Parts"; world.add_child(group)
	for part in parts:
		var model: Node3D = (load(KIT % part[0]) as PackedScene).instantiate()
		var holder := Node3D.new(); holder.add_child(model); group.add_child(holder)
		holder.position = _local(origin, part[1], part[2]) + Vector3(0, part[5], 0)
		# Mapbox model-rotation z: clockwise seen from above; Godot turns anticlockwise about +Y.
		holder.rotation.y = -deg_to_rad(part[3])
		model.scale = Vector3(part[4][0], part[4][2], part[4][1]) # [x, model z, model y] (either order gives this, see parts()).
	return group

## The farm's core cells, flat, as thin squares (where the real building stands on the map).
func _cells(farm: Dictionary, frame: Dictionary, origin: Array) -> void:
	var mesh := ImmediateMesh.new()
	var mat := StandardMaterial3D.new(); mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mat.albedo_color = Color("#3E9B55")
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for run in farm.zones.core.runs:
		for k in int(run[2]):
			var x := float(run[1]) + k; var y := float(run[0])
			_square(mesh, frame, origin, x, y, x + 1.0, y + 1.0, 0.02)
	mesh.surface_end()
	var node := MeshInstance3D.new(); node.name = "Cells"; node.mesh = mesh; world.add_child(node)

## Each sample building's footprint on the grid, raised to the deck: the part must stand on it.
func _footprints(frame: Dictionary, origin: Array, deck: float) -> void:
	var mesh := ImmediateMesh.new()
	var mat := StandardMaterial3D.new(); mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mat.albedo_color = Color("#D2493F")
	mat.no_depth_test = true
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, mat)
	for b in YARD:
		var size := Vector2(b[5], b[4]) if int(b[3]) % 2 else Vector2(b[4], b[5])
		_square(mesh, frame, origin, b[1] - size.x * 0.5, b[2] - size.y * 0.5, b[1] + size.x * 0.5, b[2] + size.y * 0.5, deck + 0.05)
	mesh.surface_end()
	var node := MeshInstance3D.new(); node.name = "Foot"; node.mesh = mesh; world.add_child(node)

func _square(mesh: ImmediateMesh, frame: Dictionary, origin: Array, x0: float, y0: float, x1: float, y1: float, h: float) -> void:
	var corners := [[x0, y0], [x1, y0], [x1, y1], [x0, y1]]
	var points: Array = corners.map(func(c):
		var ll: Array = Minis._place(frame, c[0], c[1], 0)
		return _local(origin, ll[0], ll[1]) + Vector3(0, h, 0))
	for i in 4:
		mesh.surface_add_vertex(points[i]); mesh.surface_add_vertex(points[(i + 1) % 4])

func _shot(name: String) -> void:
	for i in 6: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name))
