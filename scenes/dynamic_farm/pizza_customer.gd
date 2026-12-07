extends TextureRect
## The customer behind the counter (C-439; SEN-C-435 S01 / S06 / S07): a shared avatar rig in its own small 3D stage,
## shown between the counter art's back wall and its front ledge (SEN-C-441 counter.tscn's GuestSocket). The look is the
## server's `look_seed` put together the way the map's passers-by are (SeededOutfit over Avatar's catalog, which already
## leaves out the demo denylist; C-434 §4.3): the same order always shows the same person. No block or stand-in figure
## (LOCK-24): until the rig's parts are in, nothing shows.
## walk_in() brings them to the counter (the rig's walk clip), react(tier) plays the server's grade: a happy hop and a
## wave for Perfect, a nod for Great, still for Okay, a head shake for the last; leave() walks them out again.
## The shift's flow waits on these as SEN-C-485 hands them over (C-485#25): `await walk_in()` (false when cut short),
## `await leave()`, or the `arrived` / `departed` signals; stand() for one already at the counter, clear_look() to clear
## the counter at once. SEN-C-485 re-keys the motions behind the same calls.
signal arrived
signal departed
## One walk in or out: each caller waits on its own, so a listener starting the next motion never takes the last one's
## end (or its cutting short) for its own.
class Move:
	signal finished(completed: bool)

const SeededOutfit = preload("res://modules/avatar/seeded_outfit.gd")
## The stage's picture (2× the shown size for sharpness) and where the figure stands in it.
const STAGE := Vector2i(360, 480)
const CAMERA_Y := 1.05
const CAMERA_Z := 3.1
const FOV := 30.0
const WALK_FROM := -1.6
const WALK_S := 1.2

var viewport: SubViewport
var rig: Node3D
var _holder: Node3D
var _camera: Camera3D
var _look := -1
var _tween: Tween
var _move: Move

func _init() -> void:
	name = "Customer"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	viewport = SubViewport.new()
	viewport.name = "Stage"
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.size = STAGE
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	add_child(viewport)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_CLEAR_COLOR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("fff1de")
	env.environment.ambient_light_energy = 0.78
	viewport.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, -24, 0)
	sun.light_color = Color("ffe2bf")
	sun.light_energy = 0.95
	viewport.add_child(sun)
	_camera = Camera3D.new()
	_camera.fov = FOV
	_camera.transform = Transform3D(Basis(), Vector3(0, CAMERA_Y, CAMERA_Z)).looking_at(Vector3(0, CAMERA_Y - 0.12, 0), Vector3.UP)
	viewport.add_child(_camera)
	_holder = Node3D.new()
	_holder.name = "Spot"
	viewport.add_child(_holder)
	texture = viewport.get_texture()

## The customer for `look_seed`: built once per look (a new customer replaces the last).
func show_look(look_seed: int) -> void:
	if look_seed == _look and rig != null: return
	_look = look_seed
	if rig != null: rig.queue_free()
	rig = null
	var avatar := get_node_or_null("/root/Avatar")
	if avatar == null or not avatar.has_method("create_rig"): return
	rig = avatar.create_rig()
	for child in rig.get_children():
		if child is RigActivity:
			child.reduced_distance = 50.0
			child.sleep_distance = 80.0
	_holder.add_child(rig)
	rig.config_applied.connect(func(_c): _idle())
	rig.apply_config(SeededOutfit.config_for("pizza:%d" % look_seed))

func _idle() -> void:
	if rig != null and rig.has_method("play_motion"): rig.play_motion("idle")

## Standing at the counter at once (a customer already waiting).
func stand() -> void:
	_kill()
	_holder.position = Vector3.ZERO
	_holder.rotation = Vector3.ZERO
	_idle()

## In through the door to the counter (C-435 §2.1: 1.2 s), then `arrived`: true at the counter, false when another
## motion cut the walk short.
func walk_in() -> bool:
	_kill()
	if rig == null or not is_inside_tree():
		stand()
		arrived.emit()
		return true
	_holder.position = Vector3(WALK_FROM, 0, -0.2)
	_holder.rotation.y = deg_to_rad(70.0)
	if rig.has_method("play_motion"): rig.play_motion("walk")
	_tween = create_tween()
	_tween.tween_property(_holder, "position", Vector3.ZERO, WALK_S).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_tween.parallel().tween_property(_holder, "rotation:y", 0.0, WALK_S * 0.6).set_delay(WALK_S * 0.4)
	var move := _start_move()
	_tween.tween_callback(func(): _idle(); arrived.emit(); _end_move(move))
	return await move.finished

## The grade's reaction (the server's tier).
func react(tier: String) -> void:
	_kill()
	_tween = create_tween()
	match tier:
		"perfect":
			if rig != null and rig.has_method("play_motion"): rig.play_motion("emote_wave")
			for i in 2:
				_tween.tween_property(_holder, "position:y", 0.16, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
				_tween.tween_property(_holder, "position:y", 0.0, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		"great":
			_tween.tween_property(_holder, "position:y", 0.08, 0.14).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			_tween.tween_property(_holder, "position:y", 0.0, 0.16)
		"bad":
			for a in [12.0, -12.0, 9.0, -9.0, 0.0]:
				_tween.tween_property(_holder, "rotation:y", deg_to_rad(a), 0.11)
		_:
			_tween.tween_interval(0.2)
	_tween.tween_interval(1.2)
	_tween.tween_callback(_idle)

## Out of the door again (the order settled or let go), then gone and `departed`. Off the station, or with nobody
## there, they are gone at once.
func leave() -> void:
	if rig == null or not is_inside_tree():
		clear_look()
		departed.emit()
		return
	_kill()
	if rig.has_method("play_motion"): rig.play_motion("walk")
	_tween = create_tween()
	_tween.tween_property(_holder, "rotation:y", deg_to_rad(-110.0), WALK_S * 0.3)
	_tween.tween_property(_holder, "position", Vector3(WALK_FROM, 0, -0.2), WALK_S).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	var move := _start_move()
	_tween.tween_callback(func():
		_move = null
		clear_look()
		departed.emit()
		move.finished.emit(true))
	await move.finished

## Gone from the counter at once (the counter cleared, nobody waiting).
func clear_look() -> void:
	_kill()
	if rig != null: rig.queue_free()
	rig = null
	_look = -1
	_holder.position = Vector3.ZERO
	_holder.rotation = Vector3.ZERO

func _start_move() -> Move:
	_move = Move.new()
	return _move

func _end_move(move: Move) -> void:
	if _move == move: _move = null
	move.finished.emit(true)

## Stops the motion under way; a walk waited on ends as cut short.
func _kill() -> void:
	if _tween != null and _tween.is_valid(): _tween.kill()
	_tween = null
	if _move != null:
		var cut := _move
		_move = null
		cut.finished.emit(false)
