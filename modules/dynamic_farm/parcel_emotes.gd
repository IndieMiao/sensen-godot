extends RefCounted
## C-394: the fixed emotes in the dynamic farm's shared rooms (SEN-C-305 §2.4; SEN-C-327 D-819 图 3, 3A recommended and
## SEN-Q-492 R4: the player's own figure opens the ring, no HUD key). Four emotes, no words: Wave (the rig's own clip),
## Thumbs up, Heart and Laugh (a hop where one stands); the icons are SEN-C-393's (assets/ui/v3/emote, the 128 cut).
##
## - Opening (3A): a tap on the player's own figure — the finger down inside its box (P0Actor.screen_box) grown HIT_GROW
##   each side, up within TAP_MS, moved at most TAP_MOVE — opens the ring over the head: four Ø48 white keys (elevation
##   e3, icon 26) on an arc, popping in M-14 style STAGGER_MS apart. Any other press is the floating joystick as before
##   (LOCK-01). Walking, fishing or seated the ring does not open (the room decides: can_emote). A tap anywhere else, or
##   RING_IDLE_S with nothing pressed, folds it (CLOSE_MS). It is over every name tag and bubble.
## - Sending (3B): a key folds the ring and puts the emote's bubble over the player's head (Ø40 white, a 6 tail down, icon
##   22) for BUBBLE_S (M-14: in, a ±2 bob, out); Wave plays the clip, the others hop. The room hears it through P0Online
##   emote() and the others in the layer show the same bubble over that player's name tag, with the clip or the hop
##   (OnlineCrowd.emote). Not joined (signed out, the room out of reach): only the player sees it.
## - Cooldown (3C): COOLDOWN_S per player. The ring still opens; its keys at half opacity with an `action/primary` arc
##   (ARC_W) showing what is left; a key then only shakes (M-02), no toast. The server counts one in 2.75 s at most.
## Only shown: an emote is never saved and gives nothing. Accessibility names (Wave, Thumbs up, Heart, Laugh, C-327#33)
## are for screen readers only; nothing is written on the screen.

const OnlineCrowd = preload("res://modules/net/online_crowd.gd")

const KINDS := ["wave", "thumbs_up", "heart", "laugh"]
const NAMES := {"wave": "Wave", "thumbs_up": "Thumbs up", "heart": "Heart", "laugh": "Laugh"}
const ICONS := {
	"wave": preload("res://assets/ui/v3/emote/icon_emote_wave.png"),
	"thumbs_up": preload("res://assets/ui/v3/emote/icon_emote_thumbs_up.png"),
	"heart": preload("res://assets/ui/v3/emote/icon_emote_heart.png"),
	"laugh": preload("res://assets/ui/v3/emote/icon_emote_laugh.png"),
}
## The player's own bubble (the others' are their room ids).
const SELF := -1

const COOLDOWN_S := 3.0
const BUBBLE_S := 2.0
const RING_IDLE_S := 4.0
## A tap on one's own figure (D-819 图 3 交互细节).
const TAP_MS := 250
const TAP_MOVE := 8.0
const HIT_GROW := 8.0
## Sizes (D-819 3A–3C; C-393 README §2).
const KEY := 48.0
const KEY_ICON := 26.0
const BUBBLE := 40.0
const BUBBLE_ICON := 22.0
const TAIL := 6.0
## The bubble's tail tip this far over the name tag (over the head for the player, who has no tag).
const ABOVE := 6.0
## The ring: KEYS on an arc of this radius, RING_STEP degrees apart, its lowest keys' bottom this far over the head.
const RING_R := 104.0
const RING_STEP := 30.0
const RING_CLEAR := 8.0
## Keys stay this far inside the screen's sides.
const RING_EDGE := 8.0
const ARC_W := 2.5
## Motion: M-14 (in 200 TRANS_BACK / EASE_OUT from the tail tip, a ±2 bob over 1600, out 120 to 0.8 and clear), the
## ring's keys STAGGER_MS apart and folding in CLOSE_MS; M-02 (±4 three times over 200, linear) for a cooling key.
const POP_MS := 200
const STAGGER_MS := 20
const CLOSE_MS := 120
const EXIT_MS := 120
const BOB := 2.0
const BOB_MS := 1600
const SHAKE := 4.0
const SHAKE_MS := 200

## Whether a scene tap is a tap on the player's own figure: down inside `box` (its screen box) grown HIT_GROW, up within
## TAP_MS, moved at most TAP_MOVE.
static func self_tap(box: Rect2, start: Vector2, end: Vector2, held_ms: int) -> bool:
	return box.has_area() and box.grow(HIT_GROW).has_point(start) and held_ms <= TAP_MS and start.distance_to(end) <= TAP_MOVE

## C-398: a figure's screen box as P0Actor.screen_box has it, for a scene whose player is not a P0Actor (the farm's, with
## its own rig): feet at `feet` (global), up to the outfit's top once `rig` has drawn (else P0Actor.HEAD_M), and
## P0Actor.HALF_WIDTH_M either side of the body's axis.
static func figure_box(camera: Camera3D, feet: Vector3, rig: Node3D) -> Rect2:
	if camera == null: return Rect2()
	var box := DressingCamera.merged_aabb(rig) if rig != null else AABB()
	var top := box.end.y if box.has_volume() else feet.y + P0Actor.HEAD_M
	var at := camera.unproject_position(feet)
	var head := camera.unproject_position(Vector3(feet.x, top, feet.z))
	var side := camera.unproject_position(feet + camera.global_basis.x * P0Actor.HALF_WIDTH_M).x - at.x
	var r := Rect2(at, Vector2.ZERO).expand(head)
	return Rect2(r.position.x - absf(side), r.position.y, r.size.x + absf(side) * 2.0, r.size.y)

## The top middle of a screen box: where the player's head is on the screen.
static func head_of(box: Rect2) -> Vector2:
	return Vector2(box.get_center().x, box.position.y)

## The ring's key centres over `head` on a screen `view` wide: an arc opening upward, the outer keys lower, the whole
## kept RING_EDGE inside the sides.
static func ring_points(head: Vector2, view_w: float) -> Array[Vector2]:
	return Kit.ring_points(head, view_w)

## Drawing and input helpers the inner classes share (an inner class does not see the outer script's functions).
class Kit:
	static func ring_points(head: Vector2, view_w: float) -> Array[Vector2]:
		var n := KINDS.size()
		var low := RING_R * sin(deg_to_rad(90.0 - RING_STEP * (n - 1) * 0.5))   # the outer keys' rise over the centre
		var centre := Vector2(head.x, head.y - RING_CLEAR - KEY * 0.5 + low)
		var out: Array[Vector2] = []
		for i in n:
			var a := deg_to_rad(-90.0 - RING_STEP * (n - 1) * 0.5 + RING_STEP * i)
			out.append(centre + Vector2(cos(a), sin(a)) * RING_R)
		var lo := out[0].x - KEY * 0.5 - RING_EDGE
		var hi := out[n - 1].x + KEY * 0.5 + RING_EDGE - view_w
		var shift := -lo if lo < 0.0 else (-hi if hi > 0.0 and view_w > 0.0 else 0.0)
		for i in n: out[i].x += shift
		return out

	static func circle(radius: float, shadow: bool) -> StyleBoxFlat:
		var box := StyleBoxFlat.new()
		box.bg_color = UiTokens.COLOR_WORLD_BUBBLE
		box.set_corner_radius_all(int(radius))
		box.anti_aliasing = true
		if shadow:
			box.shadow_color = UiTokens.ELEVATION_E3_COLOR
			box.shadow_size = int(UiTokens.ELEVATION_E3_BLUR * 0.5)
			box.shadow_offset = Vector2(0, UiTokens.ELEVATION_E3_OFFSET_Y)
		return box

	static func up(e: InputEvent) -> bool:
		return (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed) or (e is InputEventScreenTouch and not e.pressed)

	static func down(e: InputEvent) -> bool:
		return (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and e.pressed) or (e is InputEventScreenTouch and e.pressed)

## One of the ring's keys: a Ø48 white key, the emote's icon 26; cooling, half opacity and the arc of what is left.
class EmoteKey extends Control:
	var kind := ""
	var layer: Control
	## The cooldown still to go, 0–1 (0: ready). Compared exactly: C-408, a cooldown stepped down at a fixed frame time
	## ends on a remainder near 1e-15 and then 0, which is_equal_approx took as no change (the key stayed at half opacity).
	var cooling := 0.0:
		set(v):
			if v == cooling: return
			cooling = v
			modulate.a = 0.5 if v > 0.0 else 1.0
			queue_redraw()
	## Its place on the ring (its centre) and the M-02 shake's offset from it.
	var at := Vector2.ZERO
	var shake_x := 0.0:
		set(v):
			shake_x = v
			position = at - size * 0.5 + Vector2(shake_x, 0)
	var _box := Kit.circle(KEY * 0.5, true)

	func _init(k: String) -> void:
		kind = k
		name = "Emote_" + k
		size = Vector2(KEY, KEY)
		custom_minimum_size = size
		pivot_offset = size * 0.5
		mouse_filter = Control.MOUSE_FILTER_STOP
		set("accessibility_name", NAMES[k])   # screen readers only: the ring shows no words

	func _draw() -> void:
		draw_style_box(_box, Rect2(Vector2.ZERO, size))
		draw_texture_rect(ICONS[kind], Rect2((size - Vector2(KEY_ICON, KEY_ICON)) * 0.5, Vector2(KEY_ICON, KEY_ICON)), false)
		if cooling > 0.0:
			var r := KEY * 0.5 + ARC_W * 0.5
			draw_arc(size * 0.5, r, -PI * 0.5, -PI * 0.5 + TAU * cooling, 48, UiTokens.COLOR_ACTION_PRIMARY, ARC_W, true)

	func _gui_input(e: InputEvent) -> void:
		if Kit.up(e):
			accept_event()
			if layer != null: layer.call("choose", kind)
		elif Kit.down(e): accept_event()

## A bubble over a head: Ø40 white with a 6 tail down, the emote's icon 22; its pivot is the tail's tip.
class Bubble extends Control:
	var kind := ""
	var left := BUBBLE_S
	var age := 0.0
	var leaving := false
	var _box := Kit.circle(BUBBLE * 0.5, true)

	func _init(k: String) -> void:
		kind = k
		name = "Bubble_" + k
		size = Vector2(BUBBLE, BUBBLE + TAIL)
		pivot_offset = Vector2(BUBBLE * 0.5, BUBBLE + TAIL)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_style_box(_box, Rect2(0, 0, BUBBLE, BUBBLE))
		var mid := BUBBLE * 0.5
		draw_colored_polygon(PackedVector2Array([Vector2(mid - TAIL, BUBBLE - 1.0), Vector2(mid + TAIL, BUBBLE - 1.0), Vector2(mid, BUBBLE + TAIL)]),
			UiTokens.COLOR_WORLD_BUBBLE)
		draw_texture_rect(ICONS[kind], Rect2(Vector2(mid, mid) - Vector2(BUBBLE_ICON, BUBBLE_ICON) * 0.5, Vector2(BUBBLE_ICON, BUBBLE_ICON)), false)

	func pop() -> void:
		scale = Vector2.ZERO
		var t := create_tween()
		t.tween_property(self, "scale", Vector2.ONE, POP_MS / 1000.0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	func leave() -> void:
		if leaving: return
		leaving = true
		var t := create_tween().set_parallel()
		t.tween_property(self, "scale", Vector2(0.8, 0.8), EXIT_MS / 1000.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		t.tween_property(self, "modulate:a", 0.0, EXIT_MS / 1000.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		t.chain().tween_callback(queue_free)

	## Its tail's tip at `tip` (INF: hidden), bobbing.
	func place(tip: Vector2) -> void:
		visible = tip.is_finite()
		if visible: position = tip - pivot_offset + Vector2(0, roundf(sin(age * TAU * 1000.0 / BOB_MS) * BOB))

## The room's emote layer, full rect in its HUD over the other players' name tags and under its top bar: the bubbles,
## and over them the ring. Takes input only while the ring is open (a press outside its keys folds it).
class Layer extends Control:
	## The player's own emote, once it is sent (not on a cooling key): the room plays Wave's clip on the player.
	signal emoted(kind: String)

	## The room's connection (null: alone, only the player sees the bubble), its crowd (OnlineCrowd: the others' clip or hop)
	## and its name tags (parcel_room_online.gd NameTags: where the others' bubbles sit); the player's rig hops.
	var online: P0Online
	var crowd: Node
	var tags: Control
	var self_rig: Node3D
	var cooldown_left := 0.0
	var ring_open := false
	var keys := {}       # kind → EmoteKey
	var bubbles := {}    # SELF or a room id → Bubble
	var _bubble_root: Control
	var _ring: Control
	var _idle_left := 0.0
	var _hop_t := -1.0
	var _head := Vector2.INF
	## A press outside the open ring is being taken to its release (_gui_input), and for how long.
	var _swallowing := false
	var _swallow_s := 0.0
	## A release that never came (the gesture lost): the layer lets input through after this, the pointer up.
	const SWALLOW_MAX_S := 1.0

	func _init() -> void:
		name = "Emotes"
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bubble_root = Control.new()
		_bubble_root.name = "Bubbles"
		_bubble_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_bubble_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_bubble_root)
		_ring = Control.new()
		_ring.name = "Ring"
		_ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_ring)
		for k in KINDS:
			var key := EmoteKey.new(k)
			key.layer = self
			key.visible = false
			_ring.add_child(key)
			keys[k] = key

	## The room's connection: the others' emotes come in through it, the player's go out; its join names the emotes this
	## build draws, so the room sends it the others'.
	func attach(o: P0Online) -> void:
		online = o
		if o == null: return
		o.emotes = KINDS.duplicate()
		if not o.emoted.is_connected(remote): o.emoted.connect(remote)

	## Opens the ring over `head` (the player's head on the screen); nothing when it is open already.
	func open_ring(head: Vector2) -> void:
		if ring_open or not head.is_finite(): return
		ring_open = true
		_idle_left = RING_IDLE_S
		mouse_filter = Control.MOUSE_FILTER_STOP
		_place_ring(head)
		_show_cooling()
		var i := 0
		for k in KINDS:
			var key: EmoteKey = keys[k]
			key.visible = true
			key.scale = Vector2.ZERO
			var t := key.create_tween()
			t.tween_interval(STAGGER_MS * i / 1000.0)
			t.tween_property(key, "scale", Vector2.ONE, POP_MS / 1000.0).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			i += 1

	## Folds the ring (a tap outside it, a key sent, RING_IDLE_S idle, the room taking the player elsewhere).
	func close_ring() -> void:
		if not ring_open: return
		ring_open = false
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		for k in KINDS:
			var key: EmoteKey = keys[k]
			var t := key.create_tween()
			t.tween_property(key, "scale", Vector2.ZERO, CLOSE_MS / 1000.0).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
			t.tween_callback(func(): if not ring_open: key.visible = false)

	## A key: the emote goes (bubble, clip or hop, the room) unless the player is cooling down; then the key only shakes.
	## Returns whether it went.
	func choose(kind: String) -> bool:
		if not ring_open or not KINDS.has(kind): return false
		if cooldown_left > 0.0:
			_idle_left = RING_IDLE_S
			_shake(keys[kind])
			return false
		cooldown_left = COOLDOWN_S
		close_ring()
		show_bubble(SELF, kind)
		if kind != "wave": _hop_t = 0.0
		emoted.emit(kind)
		if online != null: online.emote(kind)
		return true

	## Another player's emote from the room: their bubble over their name tag, their clip or hop.
	func remote(id: int, kind: String) -> void:
		if not KINDS.has(kind): return
		show_bubble(id, kind)
		if crowd != null and crowd.has_method("emote"): crowd.call("emote", id, kind)

	## A new bubble over `id` (SELF: the player), in place of one still showing there.
	func show_bubble(id: int, kind: String) -> void:
		var old = bubbles.get(id)
		if is_instance_valid(old): (old as Node).queue_free()
		var b := Bubble.new(kind)
		b.name = "Bubble_%s" % ("self" if id == SELF else str(id))
		b.visible = false
		_bubble_root.add_child(b)
		bubbles[id] = b
		b.pop()

	## One frame: `head` is the player's head on the screen (INF: off it).
	func step(dt: float, head: Vector2) -> void:
		_head = head
		if _swallowing:
			_swallow_s += dt
			if _swallow_s > SWALLOW_MAX_S and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT): _release_input()
		cooldown_left = maxf(0.0, cooldown_left - dt)
		if ring_open:
			_show_cooling()
			_idle_left -= dt
			if _idle_left <= 0.0 or not head.is_finite(): close_ring()
			else: _place_ring(head)
		if _hop_t >= 0.0:
			_hop_t += dt
			var y := OnlineCrowd.emote_hop(_hop_t)
			if is_instance_valid(self_rig): self_rig.position.y = y
			if _hop_t >= OnlineCrowd.EMOTE_HOP_S: _hop_t = -1.0
		for id in bubbles.keys():
			var held = bubbles[id]
			if not is_instance_valid(held) or (held as Node).is_queued_for_deletion():
				bubbles.erase(id)
				continue
			var b: Bubble = held
			if id != SELF and online != null and not online.members.has(id):   # left the room (or the connection reset)
				b.queue_free()
				bubbles.erase(id)
				continue
			b.age += dt
			b.left -= dt
			if b.left <= 0.0: b.leave()
			b.place(bubble_tip(id))

	## Where bubble `id`'s tail tip goes: over the player's head, or over that player's name tag (INF: not shown).
	func bubble_tip(id: int) -> Vector2:
		if id == SELF: return _head - Vector2(0, ABOVE) if _head.is_finite() else Vector2.INF
		var tag: Control = tags.call("tag", id) if tags != null else null
		if tag == null or not tag.visible: return Vector2.INF
		return Vector2(tag.position.x + tag.size.x * 0.5, tag.position.y - ABOVE)

	## The room is left or covered: the ring folds at once, the bubbles go, the player stands back on the ground.
	func close() -> void:
		ring_open = false
		_swallowing = false
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		for k in KINDS: (keys[k] as EmoteKey).visible = false
		for id in bubbles: if is_instance_valid(bubbles[id]): (bubbles[id] as Node).queue_free()
		bubbles.clear()
		if _hop_t >= 0.0 and is_instance_valid(self_rig): self_rig.position.y = 0.0
		_hop_t = -1.0

	func key(kind: String) -> Control: return keys.get(kind)
	## The bubble showing over `id` (SELF: the player), null when none (one gone or on its way out counts as none).
	func bubble(id: int) -> Control:
		var b = bubbles.get(id)
		return b if is_instance_valid(b) and not (b as Node).is_queued_for_deletion() else null

	## V-1418: a press outside the open ring folds it and is the layer's alone, to its release. A device sends one
	## touch as two presses, the emulated mouse button first and then the touch (Input, emulate_mouse_from_touch): the
	## layer keeps taking input until the gesture ends, so the touch's press and release never reach the scene's
	## touchpad (where they were a tap: the player walked there, or cast on the water).
	func _gui_input(e: InputEvent) -> void:
		if _swallowing:
			accept_event()
			if Kit.up(e): _release_input.call_deferred()   # after the gesture's other release, sent with this one
			return
		if not ring_open: return
		if Kit.down(e):
			accept_event()
			close_ring()
			_swallowing = true
			_swallow_s = 0.0
			mouse_filter = Control.MOUSE_FILTER_STOP

	## The press outside is over: the layer lets input through again (unless the ring opened meanwhile).
	func _release_input() -> void:
		_swallowing = false
		if not ring_open: mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _notification(what: int) -> void:
		if what in [NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT] and _swallowing: _release_input()

	func _place_ring(head: Vector2) -> void:
		var points := Kit.ring_points(head, get_viewport_rect().size.x if is_inside_tree() else 0.0)
		for i in KINDS.size():
			var key: EmoteKey = keys[KINDS[i]]
			key.at = points[i]
			key.shake_x = key.shake_x   # placed, keeping a shake under way

	func _show_cooling() -> void:
		var f := cooldown_left / COOLDOWN_S
		for k in KINDS: (keys[k] as EmoteKey).cooling = f

	func _shake(key: EmoteKey) -> void:
		var t := key.create_tween()
		var beat := SHAKE_MS / 1000.0 / 6.0
		for i in 3:
			t.tween_property(key, "shake_x", SHAKE, beat).set_trans(Tween.TRANS_LINEAR)
			t.tween_property(key, "shake_x", -SHAKE, beat).set_trans(Tween.TRANS_LINEAR)
		t.tween_property(key, "shake_x", 0.0, beat * 0.5).set_trans(Tween.TRANS_LINEAR)
