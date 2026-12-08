extends Control
## The customer behind the counter (C-439; SEN-C-435 S01 / S06 / S07): a shared avatar rig in its own small 3D stage,
## shown between the counter art's back wall and its front ledge (SEN-C-441 counter.tscn's GuestSocket). The look is the
## server's `look_seed` put together the way the map's passers-by are (SeededOutfit over Avatar's catalog, which already
## leaves out the demo denylist; C-434 §4.3): the same order always shows the same person. No block or stand-in figure
## (LOCK-24): until the rig's parts are in, nothing shows.
## walk_in() brings them to the counter on keyed footfalls, react(tier) plays the server's grade: a happy hop and a
## wave for Perfect, a nod for Great, still for Okay, a head shake for the last.
signal arrived
signal departed
## Each caller waits on its own motion. An arrived/departed listener can start the next motion
## immediately without inheriting the previous motion's completion or cancellation.
class Crossing:
	signal finished(completed: bool)
	var clip: StringName
	func _init(name_: StringName) -> void: clip = name_

const SeededOutfit = preload("res://modules/avatar/seeded_outfit.gd")
## The stage's picture (2× the shown size for sharpness) and where the figure stands in it.
const STAGE := Vector2i(360, 480)
## The original centred film gate clips the propeller by up to 23 source pixels on a
## walking pose. Sample an extra strip above, not below the opaque counter. Neither
## the target resolution nor the projected size/position of the guest changes.
const HEADROOM_PX := 32.0
const CAMERA_Y := 1.05
const CAMERA_Z := 3.1
const FOV := 30.0
const CROSSINGS: AnimationLibrary = preload("res://assets/pizzeria/service/animation/guest_crossing.res")
## Artist timing, from first contact to the held idle. Does not gate any command by wall clock.
@export_range(1.0, 5.0, 0.01) var entry_seconds := 1.35
## C-498 (SEN-C-485#478): on an install's first start (or after its data was cleared) the first customer's walk-in
## stood still twice (~0.33 s and ~0.26 s on a tablet's Vulkan Mobile): the first draws of a walking figure in this
## stage build its pipelines (its own world's light and environment, its transparent 2× MSAA picture), which no other
## place has drawn; a later start reads them from the engine's caches. warm_up() has a stand-in walk in, as every
## customer does, in a stage of its own made as every customer's, unseen, as the shift page opens: the first customer
## finds them built. A stand-in only dressed and posed (not walking in) still left the first customer one such frame
## (lavapipe: 0.3 s, against 0.06–0.09 s for any later customer; tools/dev/dynamic_farm/pizza_customer_warm_probe.gd).
## The stand-in's look: its parts wear every shader and surface layout the customers' pool puts on a figure (all
## avatar_toon; skinned parts with and without vertex colours, bone-held ones with and without).
## tests/dynamic_farm/test_pizza_customer_warm.gd checks the pool against it.
const WARM_LOOK := {&"body": "body00", &"eyes": "eyes00", &"hairHat": "hairhat0", &"cloth": "cloth0", &"shoes": "shoes2",
	&"messengerBag": "messengerbag2", &"glass": "glass0"}
## Frames the stand-in is drawn walking in once dressed (a part put on a frame later still gets drawn).
const WARM_FRAMES := 3
## A look that never comes in (a part that cannot load) is waited for no longer than this: the stage is drawn as it is.
const WARM_TIMEOUT_MS := 8000
## Done in this process. The pipelines belong to the figure's shaders, kept here so they outlive the stand-in.
static var warmed := false
static var _kept: Array[Shader] = []

var viewport: SubViewport
var rig: Node3D
var _holder: Node3D
var _camera: Camera3D
var _image := TextureRect.new()
var _crossing := AnimationPlayer.new()
var _move: Crossing
## The 360x480 stage travels with the customer rather than cutting them at its internal edge.
## Reproject the horizontal part of the baked root path onto the station; depth stays in 3D.
var stage_path := Vector2.ZERO:
	set(value):
		stage_path = value
		_holder.position.z = value.y
		_position_picture()
var _look := -1
var _tween: Tween

func _position_picture() -> void:
	var picture_h := minf(size.y, size.x * STAGE.y / STAGE.x)
	var px_per_m := picture_h / (2.0 * tan(deg_to_rad(FOV * 0.5)) * (CAMERA_Z - stage_path.y))
	_image.position = Vector2(stage_path.x * px_per_m, -picture_h * HEADROOM_PX / STAGE.y)

func _init() -> void:
	name = "Customer"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	var gate_h := 2.0 * _camera.near * tan(deg_to_rad(FOV * 0.5))
	_camera.set_frustum(gate_h, Vector2(0.0, gate_h * HEADROOM_PX / STAGE.y), _camera.near, _camera.far)
	_camera.transform = Transform3D(Basis(), Vector3(0, CAMERA_Y, CAMERA_Z)).looking_at(Vector3(0, CAMERA_Y - 0.12, 0), Vector3.UP)
	viewport.add_child(_camera)
	_holder = Node3D.new()
	_holder.name = "Spot"
	viewport.add_child(_holder)
	_image.texture = viewport.get_texture()
	_image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_image.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_image.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_image)
	_image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_position_picture)
	_crossing.name = "Crossing"
	add_child(_crossing)
	_crossing.animation_finished.connect(_crossing_finished)

## The customer for `look_seed`: built once per look (a new customer replaces the last).
func show_look(look_seed: int) -> void:
	if look_seed == _look and rig != null: return
	clear_look()
	_look = look_seed
	_dress(SeededOutfit.config_for("pizza:%d" % look_seed))

## C-500 (SEN-C-486 K12): each part drawn as it is (AvatarAssemblerDirect), not merged into one mesh. The merge reads
## every part's surfaces back from the rendering device, and each read waits for the GPU to finish the frames queued
## before it: on the tablet the next customer's walk-in, 7.35 s after a hand-over as the result card goes, stood still
## for one 83–117 ms frame (the frames queued then carry the result card and its full-screen scrim; after a let go,
## 50 ms at most). One figure in a stage of its own gains nothing from the merge (a draw call per part).
func _dress(config: AvatarConfig) -> void:
	var avatar := get_node_or_null("/root/Avatar")
	if avatar == null or not avatar.has_method("create_rig"): return
	rig = avatar.create_rig()
	rig.assembler = AvatarAssemblerDirect.new()
	for child in rig.get_children():
		if child is RigActivity:
			child.reduced_distance = 50.0
			child.sleep_distance = 80.0
	rig.name = "Guest"
	_holder.add_child(rig)
	_crossing.add_animation_library(&"", CROSSINGS)
	_idle()
	rig.config_applied.connect(_look_applied)
	rig.apply_config(config)

func _idle() -> void:
	if rig != null and rig.has_method("play_motion"): rig.play_motion("idle")

## A cold first load must not use up the visible entrance; later part upgrades must not restart it.
func _look_applied(_config: AvatarConfig) -> void:
	if _move != null and _move.clip == &"enter" and not _crossing.is_playing(): _start_entry()

func stand() -> void:
	_kill()
	_holder.transform = Transform3D.IDENTITY
	stage_path = Vector2.ZERO
	_idle()

func walk_in() -> bool:
	_kill()
	_holder.transform = Transform3D.IDENTITY
	# The first ready signal starts at the offscreen key, before the first visible draw.
	if rig == null:
		arrived.emit()
		return true
	_move = Crossing.new(&"enter")
	if rig.visible: _start_entry()
	return await _move.finished

func _start_entry() -> void:
	_play_crossing(&"enter", CROSSINGS.get_animation(&"enter").length / entry_seconds)

func _play_crossing(clip: StringName, speed := 1.0) -> void:
	# The usual activity LOD still owns the outfit's attachments. Only the body player yields
	# to this one-shot, so a notifier sleeping offscreen cannot stall the completion signal.
	var body := rig.get_node("AnimationPlayer") as AnimationPlayer
	body.stop()
	_crossing.play(clip, -1, speed)
	_crossing.advance(0)

func _crossing_finished(clip: StringName) -> void:
	if _move == null or clip != _move.clip: return
	var completed := _move
	_move = null
	if clip == &"enter":
		stand()
		arrived.emit()
	elif clip == &"exit":
		clear_look()
		departed.emit()
	completed.finished.emit(true)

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

## Visible goodbye, distinct from an instantaneous route reset or an off-station teardown.
func leave() -> void:
	if rig == null or not is_inside_tree() or not rig.visible:
		clear_look()
		return
	# A confirmed dismissal during the approach must not teleport the feet to the idle mark.
	if _move != null and _move.clip == &"enter" and not await _move.finished: return
	if _move == null or _move.clip != &"exit":
		_kill()
		_move = Crossing.new(&"exit")
		_holder.transform = Transform3D.IDENTITY
		_play_crossing(&"exit")
	await _move.finished

## C-498: a stand-in drawn unseen under `parent` (the shift page) once per process; null when done already. It goes
## by itself once drawn, or with `parent` (then the next shift page draws it).
static func warm_up(parent: Node) -> Control:
	if warmed or parent == null: return null
	var stand_in: Control = (load("res://scenes/dynamic_farm/pizza_customer.gd") as GDScript).new()
	stand_in.name = "CustomerWarmUp"
	parent.add_child(stand_in)
	stand_in._warm()
	return stand_in

func _warm() -> void:
	# Never shown: the picture is hidden and the stage draws by itself while it is in the tree.
	visible = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var avatar := get_node_or_null("/root/Avatar")
	if avatar != null and avatar.has_method("create_rig"):
		var look: AvatarConfig = avatar.slot_table.default_config()
		for slot in WARM_LOOK: look.slots[slot] = WARM_LOOK[slot]
		_dress(look)
		walk_in()   # not waited for: it goes on until the stand-in goes
		var until := Time.get_ticks_msec() + WARM_TIMEOUT_MS
		while is_inside_tree() and rig != null and (rig.is_busy() or not rig.visible) and Time.get_ticks_msec() < until:
			await get_tree().process_frame
		if not is_inside_tree(): return
	# Drawn after the frame's processing: the WARM_FRAMES-th wait ends after as many draws.
	for i in WARM_FRAMES + 1:
		await get_tree().process_frame
		if not is_inside_tree(): return
	if rig != null:
		for geometry in rig.find_children("*", "MeshInstance3D", true, false):
			var mi := geometry as MeshInstance3D
			for s in (mi.mesh.get_surface_count() if mi.mesh != null else 0):
				var shader := (mi.get_active_material(s) as ShaderMaterial).shader if mi.get_active_material(s) is ShaderMaterial else null
				if shader != null and not _kept.has(shader): _kept.append(shader)
	warmed = true
	clear_look()
	queue_free()

func clear_look() -> void:
	_kill()
	if rig != null:
		_crossing.remove_animation_library(&"")
		rig.config_applied.disconnect(_look_applied)
		_holder.remove_child(rig)
		rig.queue_free()
	rig = null
	_look = -1
	stage_path = Vector2.ZERO

func _kill() -> void:
	if _crossing.is_playing(): _crossing.stop(true)
	if _tween != null and _tween.is_valid(): _tween.kill()
	_tween = null
	if _move != null:
		var cancelled := _move
		_move = null
		cancelled.finished.emit(false)
