extends SceneTree
## SEN-C-796 layout probe: the Aquatic Park pier seen straight down, its deck (walk_polygon), water (water_polygon) and the
## fishing edge (fish_edge) drawn over it with metre ticks, and the ten fishing spots' zones (the rules' fishing.spots) each
## in its own colour with its level and name at its sign. Desktop frame, not device evidence.
##   godot --path . --resolution 1200x900 --script res://tools/dev/dynamic_farm/c796_layout_probe.gd -- <out.png>
const PIER_SCENE := "res://scenes/aquatic_park/aquatic_park_pier.tscn"
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const SpotTags = preload("res://scenes/dynamic_farm/pier_spot_tags.gd")

class Overlay extends Control:
	var cam: Camera3D
	var polys: Array = []
	var labels: Array = []
	func _draw() -> void:
		for l in labels:
			var at := cam.unproject_position(Vector3(l.at.x, 0.3, l.at.y))
			draw_string(ThemeDB.fallback_font, at + Vector2(-40, 5), l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color.BLACK)
		for p in polys:
			var pts := PackedVector2Array()
			for v in p.points: pts.append(cam.unproject_position(Vector3(v.x, 0.3, v.y)))
			if p.closed: pts.append(pts[0])
			draw_polyline(pts, p.color, 2.0)
		for x in range(-10, 26, 2):
			for z in range(-12, 12, 2):
				var at := cam.unproject_position(Vector3(x, 0.3, z))
				draw_circle(at, 1.5, Color(0, 0, 0, 0.5))
				if z == -12: draw_string(ThemeDB.fallback_font, at + Vector2(-6, 14), str(x), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.BLACK)
				if x == -10: draw_string(ThemeDB.fallback_font, at + Vector2(4, 4), str(z), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.BLACK)

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var out := OS.get_cmdline_user_args()[0]
	var pier: Node3D = (load(PIER_SCENE) as PackedScene).instantiate()
	root.add_child(pier)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = 26.0
	root.add_child(cam)
	cam.global_position = Vector3(7, 40, -1)
	cam.look_at(Vector3(7, 0, -1), Vector3(0, 0, -1))
	cam.current = true
	var light := DirectionalLight3D.new()
	root.add_child(light)
	light.rotation_degrees = Vector3(-60, 30, 0)
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var o := Overlay.new()
	o.cam = cam
	o.set_anchors_preset(Control.PRESET_FULL_RECT)
	for item in [["walk_polygon", Color.SADDLE_BROWN, true], ["water_polygon", Color.BLUE, true], ["fish_edge", Color.RED, false]]:
		var pts: Array = []
		for v in pier.get_meta(item[0], PackedVector2Array()): pts.append(v)
		o.polys.append({"points": pts, "color": item[1], "closed": item[2]})
	var f: Dictionary = ParcelFarm.rules().fishing
	var hues := [0.0, 0.08, 0.16, 0.3, 0.45, 0.55, 0.65, 0.75, 0.85, 0.93]
	for i in (f.spots as Array).size():
		var sp: Dictionary = f.spots[i]
		var pts: Array = []
		for q in sp.zone: pts.append(Vector2(float(q[0]), float(q[1])))
		o.polys.append({"points": pts, "color": Color.from_hsv(hues[i], 0.9, 0.85), "closed": true})
		o.labels.append({"at": SpotTags.anchor_of(sp, f.pier.water_polygon), "text": SpotTags.text_of(sp)})
	layer.add_child(o)
	for i in 20: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out)
	var edge: PackedVector2Array = pier.get_meta("fish_edge", PackedVector2Array())
	var total := 0.0
	for i in edge.size() - 1: total += edge[i].distance_to(edge[i + 1])
	print("fish_edge points ", edge.size(), " length ", total, " first ", edge[0], " last ", edge[edge.size() - 1])
	quit(0)
