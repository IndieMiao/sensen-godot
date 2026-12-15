extends Node3D
## Placing a building (C-150; the first house Q-40): the main farm's placement look on the parcel. A press or drag on
## the scene moves the see-through model (its middle under the finger); its cells fill green or red with their edge,
## grid lines fade out over HALO_R core cells round it and the protected path's cells in reach show sand. The bottom
## is the shared UiPlaceBar, `Cancel · Rotate · Build` (Rotate is the bar's middle key P0's Decorate uses, a quarter
## turn in place each press: 0, 90, 180, 270°, 所有者 SEN-C-134#22 第 3 题); with three keys the reason a spot is not
## valid shows above the bar. The caller sends the command and ends the mode.
## C-229 moving a built building (SEN-C-227 README §5): the same preview, its main key `Move` (`confirm_word`), starting
## where the building stands; `origin` (its cells there) keeps a white dashed outline of the old footprint.
## C-288 (G05): two fingers pan and pinch the camera (LOCK-01 v2: in the modal edit mode two fingers zoom and pan, the
## camera never turns); a second finger never moves the preview. One finger landing first moved it under itself; when
## the second follows within TWO_FINGER_GRACE_MS that move is taken back (the fingers of a pinch land a moment apart).
## Until every finger is up, the one left does nothing. `from` / `to`: the fingers' middle before and now; `factor`: the
## zoom's change (over 1 out). The host (dynamic_farm.gd `camera_gesture`) moves the camera.
## SEN-C-800 (the edit mode; the owner on SEN-Q-1264: "单指空白处可以拖拽镜头(pan), 双指可缩放"): with `pan_off_preview`
## a finger pressed on the preview (its cells or its model on the screen) drags it, one pressed elsewhere pans the camera
## (camera_gesture with factor 1) and leaves the preview where it is.
signal camera_gesture(from: Vector2, to: Vector2, factor: float)
signal confirmed(at: Vector2i, rotation: int)
signal cancelled

const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const Art = preload("res://modules/farm/farm_art.gd")
# The main farm's placement look (P0FarmDecor, spec v2 284), kept here so the parcel scene does not load the P0 farm.
## The may-stand fill: the primary at 30 % (UiPalette: the dynamic farm's own primary, SEN-C-687), read when painted.
static func ok_fill() -> Color: return Color(UiPalette.primary(), 0.30)
const BAD_FILL := Color(UiTokens.COLOR_DANGER, 0.35)
const SAND := Color(0.86, 0.74, 0.50, 0.30)
const HALO_R := 3
const HALO_A := 0.5
const GRID_LIFT := 0.026
const EDGE_LIFT := 0.032
const FILL_LIFT := 0.030
## Rotate turns the model over this long, ease-out (SEN-C-227 README §8).
const TURN_MS := 160.0
## C-229: the old footprint's outline when moving: white dashes, this many to a cell side, this share of it drawn.
const ORIGIN_DASHES := 2
const ORIGIN_DASH := 0.32
const ORIGIN_WIDTH := 0.05
const ORIGIN_LIFT := 0.034
const ORIGIN_COLOR := Color(1, 1, 1, 0.9)
## C-288: a second finger this soon after the first takes back the first one's move (see camera_gesture).
const TWO_FINGER_GRACE_MS := 250
## Mouse wheel (desktop): one notch zooms by this.
const WHEEL_ZOOM := 1.08

var at := Vector2i.ZERO
var rotation_steps := 0
var reason := ""
## The main key's verb (set before setup): `Build`, or `Move` when moving a built building (C-229).
var confirm_word := "Build"
## C-229: the cells the moved building stands on now (set before setup), outlined in white dashes; [] when placing.
var origin: Array = []
var _origin_dashes: Array[MeshInstance3D] = []
## SEN-C-800: a finger off the preview pans instead of moving it (set before setup; the edit mode's moves).
var pan_off_preview := false
## SEN-C-800: the press panning the camera (off the preview) and where its finger was last.
var _panning := false
var _pan_last := Vector2.ZERO
## The building type (a key of the rules' `buildings`) and its footprint unturned.
var type := ""
var base := Vector2i.ONE
var _data: Dictionary
var _walk: RefCounted
var _camera: Camera3D
var _taken := {}
var _path := {}
var _walk_blocked := {}
## The same with the core obstacles cleared (C-175): a spot valid then reads Building.CLEAR, not Space taken.
var _cleared := {}
var _ghost: Node3D
var _bar: UiPlaceBar
var _fills: Array = []
var _edges: Array = []
var _halo: Array = []
var _sand: Array = []
var _finger := -1
## C-288: the fingers down (index -> position), the preview's spot before the first one pressed, when it
## pressed, and whether this touch has become a two-finger gesture (until every finger is up).
var _touches := {}
var _before_press := Vector2i.ZERO
var _pressed_ms := 0
var _two_finger := false
## How many two-finger moves reached the camera (tests).
var gesture_updates := 0
## Rotate's turn in progress (TURN_MS), else null.
var _turning: Tween
static var _outline: ImageTexture

## `building` is the type, `footprint` its unturned width × depth; `taken` / `path` / `walk_blocked` as
## Building.reason takes them; `canvas` holds the bar. `cleared`: {taken, walk_blocked} with the core obstacles gone
## (C-175), or {}; `start_rotation`: the turn the preview starts in.
func setup(building: String, footprint: Vector2i, data: Dictionary, walk: RefCounted, camera: Camera3D,
		canvas: CanvasLayer, taken: Dictionary, path: Dictionary, walk_blocked: Dictionary, start: Vector2i,
		cleared := {}, start_rotation := 0) -> void:
	type = building
	_cleared = cleared
	rotation_steps = posmod(start_rotation, 4)
	base = footprint
	_data = data
	_walk = walk
	_camera = camera
	_taken = taken
	_path = path
	_walk_blocked = walk_blocked
	name = "BuildingPlacement"
	_ghost = Node3D.new()
	_ghost.name = "BuildingPreview"
	var asset = Building.kind(type).get("asset")
	if not Building.scene(type).is_empty():
		# SEN-C-852: a processing building's own model (SEN-C-832), its materials its own: faded mesh by mesh, as the coop's yard.
		_ghost.add_child(Building.model(type, base, walk.cell_m))
		Building.Livestock.see_through(_ghost)
	elif asset is String:
		var model := Building.model(type, base, walk.cell_m) as MeshInstance3D
		model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghost.add_child(model)
		# See-through, so the cells' green / red under it reads.
		if model.material_override is StandardMaterial3D:
			# Its own copy of the shared material.
			var see_through := (model.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
			see_through.albedo_color.a = 0.6
			see_through.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			model.material_override = see_through
			for prop: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
				prop.material_override = see_through
		else:
			# SEN-C-833: the well and the cottage paint with parcel_paint (a ShaderMaterial, no alpha of its own): keep
			# that look and fade each mesh instead, as the coop's yard does (0.4 → the same 0.6 opacity). On the ghost, so
			# the model itself (the well's ring, the whole cottage) fades with its props: see_through walks descendants only.
			Building.Livestock.see_through(_ghost, 0.4)
	elif Building.kind(type).get("livestock", false):
		# C-154: the coop's yard (its scene or placeholder), see-through by each mesh's own transparency.
		var yard := Building.model(type, base, walk.cell_m)
		Building.Livestock.see_through(yard)
		_ghost.add_child(yard)
	add_child(_ghost)
	_bar = UiPlaceBar.new()
	_bar.theme = UiKit.theme()
	_bar.confirm = confirm_word
	_bar.secondary = "Rotate"
	_bar.confirmed.connect(func(): if reason == "": confirmed.emit(at, rotation_steps))
	_bar.cancelled.connect(func(): cancelled.emit())
	_bar.secondary_pressed.connect(turn)
	canvas.add_child(_bar)
	_bar.safe_bottom = _safe_bottom()
	_draw_origin()
	move_to(start)

func move_to(cell: Vector2i) -> void:
	at = cell
	reason = Building.reason(_data, at, base, rotation_steps, _taken, _path, _walk_blocked, type)
	# Refused only for the trees, bushes, rocks and weeds standing there: say what to do (C-175).
	if reason != "" and reason != Building.OUTSIDE and not _cleared.is_empty() \
			and Building.reason(_data, at, base, rotation_steps, _cleared.taken, _path, _cleared.walk_blocked, type) == "":
		reason = Building.CLEAR
	if _turning != null and _turning.is_valid(): _turning.kill()
	_ghost.transform = Building.transform(_walk, at, base, rotation_steps)
	_bar.reason = reason
	_paint()

## Rotate: a quarter turn about the footprint's middle (0 → 90 → 180 → 270 → 0°); the spot is judged again at once and
## the model turns over TURN_MS, ease-out (C-228, SEN-C-227 README §4 item 3; before it jumped).
func turn() -> void:
	var was := rotation_steps
	var from := _ghost.transform
	rotation_steps = (rotation_steps + 1) % 4
	move_to(Building.turned_at(at, base, was, rotation_steps))
	if UiMotion.reduced or not is_inside_tree(): return
	var to := _ghost.transform
	_ghost.transform = from
	var start_yaw := was * PI * 0.5
	_turning = create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	_turning.tween_method(func(t: float):
		_ghost.transform = Transform3D(Basis(Vector3.UP, start_yaw + t * PI * 0.5), from.origin.lerp(to.origin, t)),
		0.0, 1.0, UiMotion.secs(TURN_MS))
	_turning.tween_callback(func(): _ghost.transform = to)

## The save changed under the preview (a refused Build brings the current farm): judge the spot again.
func retake(taken: Dictionary, walk_blocked: Dictionary, cleared := {}) -> void:
	_taken = taken
	_walk_blocked = walk_blocked
	_cleared = cleared
	move_to(at)

## Scene point under a screen position, on the ground.
func ground_at(screen: Vector2) -> Variant:
	var from := _camera.project_ray_origin(screen)
	var direction := _camera.project_ray_normal(screen)
	if absf(direction.y) < 0.0001: return null
	var t := -from.y / direction.y
	return from + direction * t if t > 0.0 else null

## The footprint whose middle cell is under `screen`.
func move_under(screen: Vector2) -> void:
	var p = ground_at(screen)
	if p == null: return
	var cell: Vector2i = _walk.cell_at(p) - Building.middle(base, rotation_steps)
	if cell != at: move_to(cell)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			if _two_finger or (_touches.is_empty() and _on_bar(event.position)):
				if _two_finger: _touches[event.index] = event.position
				get_viewport().set_input_as_handled()
				return
			_touches[event.index] = event.position
			if _touches.size() == 1 and _finger == -1:
				_finger = event.index
				_before_press = at
				_pressed_ms = Time.get_ticks_msec()
				_press(event.position)
			elif _touches.size() >= 2:
				_begin_two_finger()
		else:
			_touches.erase(event.index)
			if event.index == _finger:
				_finger = -1
				_panning = false
			if _touches.is_empty(): _two_finger = false
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if _touches.has(event.index):
			if _two_finger and _touches.size() >= 2:
				var from := _middle()
				var spread := _spread()
				_touches[event.index] = event.position
				var factor := spread / maxf(_spread(), 1.0) if spread > 1.0 else 1.0
				gesture_updates += 1
				camera_gesture.emit(from, _middle(), factor)
			else:
				_touches[event.index] = event.position
				if event.index == _finger and not _two_finger: _drag(event.position)
		get_viewport().set_input_as_handled()
	elif event is InputEventMagnifyGesture:
		# Trackpads and some Android builds pinch natively; a raw two-finger touch already zooms, so not twice.
		if _touches.size() < 2:
			camera_gesture.emit(event.position, event.position, 1.0 / maxf(event.factor, 0.01))
		get_viewport().set_input_as_handled()
	elif event is InputEventPanGesture:
		if _touches.size() < 2:
			camera_gesture.emit(event.position, event.position - event.delta, 1.0)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION \
			and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		if event.pressed:
			camera_gesture.emit(event.position, event.position,
				1.0 / WHEEL_ZOOM if event.button_index == MOUSE_BUTTON_WHEEL_UP else WHEEL_ZOOM)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION \
			and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and not _on_bar(event.position):
			_finger = 999
			_press(event.position)
		elif not event.pressed and _finger == 999:
			_finger = -1
			_panning = false
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and _finger == 999:
		_drag(event.position)

## One finger down at `screen`: the preview's middle goes under it, or (SEN-C-800 `pan_off_preview`) off the preview
## the press pans the camera.
func _press(screen: Vector2) -> void:
	_panning = pan_off_preview and not on_preview(screen)
	_pan_last = screen
	if not _panning: move_under(screen)

func _drag(screen: Vector2) -> void:
	if not _panning:
		move_under(screen)
		return
	camera_gesture.emit(_pan_last, screen, 1.0)
	_pan_last = screen

## SEN-C-800: whether `screen` is on the preview: over its cells (one cell round them too, for a finger) or its model.
func on_preview(screen: Vector2) -> bool:
	var p = ground_at(screen)
	if p != null and Rect2i(at - Vector2i.ONE, Building.size(base, rotation_steps) + Vector2i(2, 2)).has_point(_walk.cell_at(p)):
		return true
	for mesh: VisualInstance3D in _ghost.find_children("*", "VisualInstance3D", true, false):
		var box := mesh.global_transform * mesh.get_aabb()
		var rect := Rect2()
		var first := true
		for i in 8:
			var corner := box.get_endpoint(i)
			if _camera.is_position_behind(corner): continue
			var q := _camera.unproject_position(corner)
			rect = Rect2(q, Vector2.ZERO) if first else rect.expand(q)
			first = false
		if not first and rect.has_point(screen): return true
	return false

## A second finger is down: the camera takes the gesture; a first finger's move just before it is taken back.
func _begin_two_finger() -> void:
	_two_finger = true
	_panning = false
	if _finger != -1 and Time.get_ticks_msec() - _pressed_ms <= TWO_FINGER_GRACE_MS and at != _before_press:
		move_to(_before_press)
	_finger = -1

func _middle() -> Vector2:
	var sum := Vector2.ZERO
	var points := _touches.values().slice(0, 2)
	for p: Vector2 in points: sum += p
	return sum / float(points.size())

func _spread() -> float:
	var points := _touches.values()
	return (points[0] as Vector2).distance_to(points[1] as Vector2)

## A gesture cut off (the app left the foreground): every finger is forgotten.
func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_touches.clear()
		_finger = -1
		_two_finger = false
		_panning = false

func _on_bar(screen: Vector2) -> bool:
	return _bar.card_rect().grow(8).has_point(screen)

func _exit_tree() -> void:
	if is_instance_valid(_bar): _bar.queue_free()

func _safe_bottom() -> float:
	if not (OS.has_feature("android") or OS.has_feature("ios")): return 0.0
	return UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(),
		get_viewport().get_visible_rect().size, 0.0).w

## The footprint filled green or red with its edge (C-202: its cutouts, free for anything else, left out); white grid
## lines on core cells within HALO_R, fading; the protected path's cells in reach in sand (Keep the path clear).
func _paint() -> void:
	var footprint := Building.cells(at, base, rotation_steps, Building.type_cutouts(type))
	var fill := BAD_FILL if reason != "" else ok_fill()
	var r := HALO_R
	var lines: Array = []
	var sand: Array = []
	var near := {}
	for cell in footprint:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var n: Vector2i = cell + Vector2i(dx, dy)
				var d := maxi(absi(dx), absi(dy))
				if footprint.has(n) or (near.has(n) and int(near[n]) <= d): continue
				near[n] = d
	for n: Vector2i in near:
		if not _data.by_cell.has(n) or _data.by_cell[n].zone != "core": continue
		var d: int = near[n]
		lines.append([n, Color(1, 1, 1, HALO_A * (1.0 - float(d - 1) / float(r)))])
		if _path.has(n): sand.append([n, SAND])
	_squares(_fills, footprint.map(func(c): return [c, fill]), false, FILL_LIFT)
	_squares(_edges, footprint.map(func(c): return [c, Color(fill, 1.0)]), true, EDGE_LIFT)
	_squares(_halo, lines, true, GRID_LIFT)
	_squares(_sand, sand, false, GRID_LIFT - 0.002)

func _squares(pool: Array, list: Array, outline: bool, lift: float) -> void:
	var cell_m: float = _walk.cell_m
	while pool.size() < list.size():
		var q := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2.ONE * cell_m * (1.0 if outline else 0.96)
		q.mesh = plane
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		if outline: m.albedo_texture = _outline_texture()
		q.material_override = m
		q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(q)
		pool.append(q)
	for i in pool.size():
		var q: MeshInstance3D = pool[i]
		q.visible = i < list.size()
		if not q.visible: continue
		q.position = _walk.point(list[i][0]) + Vector3(0, lift, 0)
		(q.material_override as StandardMaterial3D).albedo_color = list[i][1]

## C-229 the old footprint's outline: along each edge of `origin` with no `origin` cell beyond it, ORIGIN_DASHES white
## dashes (README §5: the old place keeps a white dashed frame, its own outline; V-710 #1).
func _draw_origin() -> void:
	if origin.is_empty(): return
	for dash in dashes(_walk, origin):
		add_child(dash)
		_origin_dashes.append(dash)

## The white dashed outline of `cells` (C-229; SEN-C-800 also a demolished building's place in the edit mode): along each
## edge with no cell of `cells` beyond it, ORIGIN_DASHES dashes, for the caller to add.
static func dashes(walk: RefCounted, cells: Array) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	var own := {}
	for cell: Vector2i in cells: own[cell] = true
	var cell_m: float = walk.cell_m
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = ORIGIN_COLOR
	for cell: Vector2i in cells:
		var middle: Vector3 = walk.point(cell)
		for step: Vector2i in Building.AROUND:
			if own.has(cell + step): continue
			var out_: Vector3 = (walk.point(cell + step) - middle) * 0.5
			var along := Vector3(-out_.z, 0.0, out_.x).normalized()
			for i in ORIGIN_DASHES:
				var dash := MeshInstance3D.new()
				dash.name = "OriginDash"
				var plane := PlaneMesh.new()
				plane.size = Vector2(cell_m * ORIGIN_DASH, ORIGIN_WIDTH)
				dash.mesh = plane
				dash.material_override = material
				dash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var offset := (float(i) + 0.5) / ORIGIN_DASHES - 0.5
				var at_ := middle + out_ + along * offset * cell_m + Vector3(0, ORIGIN_LIFT, 0)
				dash.transform = Transform3D(Basis(along, Vector3.UP, along.cross(Vector3.UP)), at_)
				out.append(dash)
	return out

## The old footprint's dashes (C-229), [] when placing a new building.
func origin_dashes() -> Array[MeshInstance3D]: return _origin_dashes

## A cell's edge: white border, clear inside (tinted per use); about 2 px at 36 px a cell.
static func _outline_texture() -> ImageTexture:
	if _outline != null: return _outline
	var n := 36
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	img.fill(Color(1, 1, 1, 0))
	for i in n:
		for w in 2:
			img.set_pixel(i, w, Color.WHITE)
			img.set_pixel(i, n - 1 - w, Color.WHITE)
			img.set_pixel(w, i, Color.WHITE)
			img.set_pixel(n - 1 - w, i, Color.WHITE)
	_outline = ImageTexture.create_from_image(img)
	return _outline
