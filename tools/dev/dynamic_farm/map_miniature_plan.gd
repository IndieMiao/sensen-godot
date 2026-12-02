extends SceneTree
## C-355 review pictures, headless (no renderer: Image only): real farms (the r8 dataset's farms/<id>.json) seen straight
## down on their own grid (+x right, +y up, one cell 6 px), with a sample C-312 mini put together by parcel_miniatures.gd
## exactly as sent to the native layer. NOT Mapbox and not a phone; what it shows is where the base and each building land.
##   grey cells      extension (walk only, outside the parcel's core)
##   green cells     core (the parcel)
##   dark outline    the core's box: the C-314 base, which covered the road and the lots beside an irregular parcel
##   tan, brown edge the C-355 bases: rectangles of the core (a second one where a building is on no earlier one)
##   red outline     each building's footprint at its true size
##   blue            each building as drawn (grown up to building_scale and max_building_m, on its base, clear of the others)
## plan.json: per farm the box, the base, every building's grown footprint, scale and lift, and how wide the cottage is on a
## 1600 px tablet at zoom 18 (0.118 m a pixel at 37.8° N, the scale V-1211 measured: 1.5 m ≈ 10–15 px).
##   curl -o p-0131026.json https://oss2.sensenjoy.cn/sensen/dynamicfarm/data/r8-ce232c99c9c8/farms/p-0131026.json
##   godot --headless --path <project> --script res://tools/dev/dynamic_farm/map_miniature_plan.gd -- <empty out dir> <farm.json>…
const Minis := preload("res://modules/dynamic_farm/map/parcel_miniatures.gd")
## Sample yards on each farm's core cells: [type, footprint middle x, y, turn].
const YARDS := {
	"p-0131026": [["cottage", 18.5, 80.5, 0], ["coop", 30.5, 30.5, 0], ["barn", 60.5, 20.0, 0], ["sheep_pen", 24.0, 60.0, 0]],
	"p-0132028": [["cottage", 20.5, 30.5, 0], ["coop", 38.5, 26.5, 0], ["barn", 26.0, 62.5, 1], ["sheep_pen", 22.0, 86.0, 2]],
	"p-0131015": [["cottage", 58.5, 90.5, 0], ["coop", 50.5, 50.5, 1]],
}
const PX := 6
## Metres a physical pixel at zoom 18, 37.8° N, density 2 (Mapbox: 40075016.686 · cos φ / (512 · 2^z) a logical pixel).
const METRES_PER_PX := 40075016.686 * 0.79016 / (512.0 * 262144.0) / 2.0

func _initialize() -> void: _run.call_deferred()

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out := args[0]
	DirAccess.make_dir_recursive_absolute(out)
	var report: Array = []
	for path in args.slice(1):
		var farm: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		var id := str(farm.block_id)
		var started := Time.get_ticks_usec()
		var frame := Minis.frame(farm, id, str(farm.dataset_version))
		var spent := (Time.get_ticks_usec() - started) / 1000.0
		var mini := {"tier": 3, "buildings": YARDS.get(id, [])}
		var feet := Minis.footprints(mini)
		var bases := Minis.base_rects(frame, feet)
		var grown := Minis.grow(feet, bases, Minis.BUILDING_SCALE, Minis.MAX_BUILDING_M / frame.cell)
		var parts := Minis.parts(mini, frame)
		var buildings: Array = []
		for i in feet.size():
			var r: Array = grown[i][0]
			buildings.append({"type": feet[i][0], "footprint": feet[i][1], "drawn": r, "scale": grown[i][1], "lift": parts[bases.size() + i][5],
				"base": grown[i][2], "width_m": (r[2] - r[0]) * frame.cell,
				"width_px_zoom18": roundi((r[2] - r[0]) * frame.cell / METRES_PER_PX),
				"true_width_px_zoom18": roundi((feet[i][1][2] - feet[i][1][0]) * frame.cell / METRES_PER_PX)})
		report.append({"block_id": id, "address": farm.get("address", ""), "cell_m": frame.cell, "box": frame.box, "bases": bases,
			"rects": frame.rects.size(), "frame_ms": spent, "base_cells_all_core": bases.all(func(b): return _all_core(farm, b)),
			"box_cells_outside_core": _outside(farm, frame.box), "buildings": buildings, "parts": parts})
		_draw(farm, frame, bases, feet, grown).save_png(out.path_join("%s_top.png" % id))
		print("MAP_MINIATURE_PLAN %s bases %s (box %s) %d rects %.1f ms" % [id, bases, frame.box, frame.rects.size(), spent])
	var file := FileAccess.open(out.path_join("plan.json"), FileAccess.WRITE)
	file.store_string(JSON.stringify({"building_scale": Minis.BUILDING_SCALE, "max_building_m": Minis.MAX_BUILDING_M, "metres_per_px_zoom18": METRES_PER_PX, "farms": report}, "  ", false))
	file.close()
	quit(0)

func _cells(farm: Dictionary, zone: String) -> Dictionary:
	var cells := {}
	for run in farm.zones.get(zone, {}).get("runs", []):
		for k in int(run[2]): cells[Vector2i(int(run[1]) + k, int(run[0]))] = true
	return cells

func _all_core(farm: Dictionary, r: Array) -> bool:
	var core := _cells(farm, "core")
	for y in range(int(r[1]), int(r[3])):
		for x in range(int(r[0]), int(r[2])):
			if not core.has(Vector2i(x, y)): return false
	return true

func _outside(farm: Dictionary, r: Array) -> int:
	var core := _cells(farm, "core")
	var n := 0
	for y in range(int(r[1]), int(r[3])):
		for x in range(int(r[0]), int(r[2])):
			if not core.has(Vector2i(x, y)): n += 1
	return n

func _draw(farm: Dictionary, frame: Dictionary, bases: Array, feet: Array, grown: Array) -> Image:
	var w := int(farm.grid.width); var h := int(farm.grid.height)
	var img := Image.create(w * PX, h * PX, false, Image.FORMAT_RGBA8)
	img.fill(Color("#F3EFE6"))
	for zone in [["extension", Color("#DCD6CB")], ["core", Color("#BFDDB4")]]:
		for c in _cells(farm, zone[0]): img.fill_rect(Rect2i(c.x * PX, (h - 1 - c.y) * PX, PX, PX), zone[1])
	for base in bases:
		_fill(img, h, base, Color("#D9B77E", 0.85))
		_outline(img, h, base, Color("#8A5A2B"), 3)
	_outline(img, h, frame.box, Color("#333333"), 2)
	for i in feet.size():
		_fill(img, h, grown[i][0], Color("#3E6FB0", 0.75))
		_outline(img, h, feet[i][1], Color("#D2493F"), 2)
	return img

func _rect(h: int, r: Array) -> Rect2i:
	return Rect2i(roundi(r[0] * PX), roundi((h - r[3]) * PX), roundi((r[2] - r[0]) * PX), roundi((r[3] - r[1]) * PX))

func _fill(img: Image, h: int, r: Array, color: Color) -> void:
	var box := _rect(h, r)
	for y in range(box.position.y, box.end.y):
		for x in range(box.position.x, box.end.x):
			if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height(): img.set_pixel(x, y, img.get_pixel(x, y).blend(color))

func _outline(img: Image, h: int, r: Array, color: Color, width: int) -> void:
	var box := _rect(h, r)
	for t in width:
		for x in range(box.position.x, box.end.x):
			for y in [box.position.y + t, box.end.y - 1 - t]: if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height(): img.set_pixel(x, y, color)
		for y in range(box.position.y, box.end.y):
			for x in [box.position.x + t, box.end.x - 1 - t]: if x >= 0 and y >= 0 and x < img.get_width() and y < img.get_height(): img.set_pixel(x, y, color)
