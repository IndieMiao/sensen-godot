extends "res://tests/dynamic_farm/test_parcel_pier.gd"
## C-348 (the owner on SEN-Q-534, docs/plans/C-298.md 2.3): the pier's camera while fishing, driven by touches handed to
## the fishing panel's input shield (as a finger's reach it over the scene):
##   the cast frames the player and the float (their midpoint in the middle of the band under the notice, over the key);
##   waiting for the bite, one finger drags the view (the ground under it follows; no joystick, the player stays), two
##   pinch it about their centre the farm's way (fingers apart closer) over 0.71–1.47× the walking view, the view stays
##   where it was left, a drag far off springs back with the player or the float on the screen, a double tap frames again;
##   the bite frames again when the float was dragged off the band;
##   the reel takes no drag or pinch (one under way ends) and keeps the float framed, the camera holding still (C-841);
##   the panel closed, the view holds until the player walks, then follows again.
## A new account's sure bite (C-252) waits on the Hook as long as the test needs. On helpers of test_parcel_pier.gd.
##   godot --headless --path . --script res://tests/dynamic_farm/test_parcel_pier_camera.gd

## Game time the framing has to settle (FISH_EASE / BITE_EASE ease to within a pixel well inside it).
const SETTLE_S := 1.5
## How near (px) the framed midpoint sits to the band's middle.
const FRAMED_PX := 1.0
## C-841: how far (px) the deck under the player may move on the screen through the reel once it is framed.
const SHAKE_PX := 1.0

func _run() -> void:
	summary = "PARCEL_PIER_CAMERA"
	_clean()
	_start = Time.get_ticks_msec()
	Pier = load("res://scenes/dynamic_farm/parcel_pier.gd")
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	_check(is_equal_approx(Pier.VIEW_RANGE.x, 1.0 / 1.4) and is_equal_approx(Pier.VIEW_RANGE.y, 1.0 / 0.68)
		and is_equal_approx(Pier.ZOOM_RANGE.x, 0.68) and is_equal_approx(Pier.ZOOM_RANGE.y, 1.4),
		"the pier's reach is the P0 pond's: %.2f–%.2f× the walking view" % [Pier.VIEW_RANGE.x, Pier.VIEW_RANGE.y])
	await _fishing_camera()
	_finish(router, real_router)

## Where the framing puts the midpoint of the player and the float (`bob`) against the band's middle (px apart).
func _off_frame(pier: Node3D, bob: Vector3) -> float:
	var band: Rect2 = pier.panel.view_band()
	var mid: Vector3 = (pier.actor.position + bob) * 0.5
	var at: Vector2 = pier.cam.unproject_position(mid)
	return absf(at.y - band.get_center().y)

func _framed(pier: Node3D) -> bool:
	return _off_frame(pier, pier.panel.landing) <= FRAMED_PX and pier.panel.view_band().has_point(_float_at(pier))

func _float_at(pier: Node3D) -> Vector2:
	return pier.cam.unproject_position(pier.panel.landing)

func _shield(pier: Node3D) -> Control:
	return pier.panel.get_node("FishingInputShield") as Control

func _touch(pier: Node3D, index: int, at: Vector2, down: bool) -> void:
	var e := InputEventScreenTouch.new()
	e.index = index
	e.position = at
	e.pressed = down
	_shield(pier).gui_input.emit(e)

func _move(pier: Node3D, index: int, from: Vector2, to: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = index
	e.position = to
	e.relative = to - from
	_shield(pier).gui_input.emit(e)

## One finger from `from` to `to` in `steps` moves, lifted at the end unless `lift` is false.
func _drag(pier: Node3D, from: Vector2, to: Vector2, steps := 4, lift := true) -> void:
	_touch(pier, 0, from, true)
	var at := from
	for k in steps:
		var next := from.lerp(to, float(k + 1) / steps)
		_move(pier, 0, at, next)
		at = next
	if lift: _touch(pier, 0, to, false)

## Two fingers about `centre`, `from` px apart to `to` px apart, then lifted.
func _pinch(pier: Node3D, centre: Vector2, from: float, to: float) -> void:
	var half := Vector2(from * 0.5, 0)
	_touch(pier, 0, centre - half, true)
	_touch(pier, 1, centre + half, true)
	_move(pier, 1, centre + half, centre + Vector2(to - from * 0.5, 0))
	_touch(pier, 1, centre + Vector2(to - from * 0.5, 0), false)
	_touch(pier, 0, centre - half, false)

func _wait(s: float) -> void:
	await _until(func() -> bool: return false, s)

func _fishing_camera() -> void:
	var store := _flaky("camera")
	var inner: RefCounted = store.inner
	var farm: Dictionary = inner._load().farm
	farm.bag["rod_starter"] = 1
	farm["fishing"] = {"cast": null, "casts": 0, "caught": {}, "landed_at": null, "gifted_at": T0 - 86400000,
		"bought": {"day": null, "counts": {}}, "last": null, "bites": 0}
	inner._save(farm, 4)
	var pier := _open_pier(store)
	await _until_read(pier)
	var panel: Node = pier.panel
	panel.auto_play = false
	var view: Vector2 = pier.get_viewport().get_visible_rect().size
	var normal: float = pier.view_size(pier._normal_size, 1.0)
	var spots := _two_spots(pier)
	_check(not spots.is_empty() and pier.tap_scene(pier.cam.unproject_position(spots[0])), "a tap on the water")
	await _until(func() -> bool: return panel.visible and panel.phase == "waiting", WALK_S + REPLY_S)
	_check(panel.phase == "waiting" and panel._sure, "the cast waits for a sure bite (%s)" % panel.phase)
	# The cast frames the player and the float.
	await _until(func() -> bool: return _framed(pier), SETTLE_S)
	var fl := _float_at(pier)
	_check(_framed(pier) and fl.x >= pier.FLOAT_EDGE - 0.5 and fl.x <= view.x - pier.FLOAT_EDGE + 0.5,
		"the cast frames the player and the float in the band (%.1f px off its middle, float at %s, band %s)" % [_off_frame(pier, panel.landing), fl, panel.view_band()])
	_check(is_equal_approx(pier.cam.size, normal), "… at the walking view's scale (%.2f)" % pier.cam.size)
	# Dragged off the band before the bite: the bite frames the float again.
	var from := view * Vector2(0.5, 0.45)
	_check(panel.phase == "waiting", "framed before the bite (%s)" % panel.phase)
	_drag(pier, from, from + Vector2(0, -panel.view_band().size.y * 0.8))
	_check(not panel.view_band().has_point(_float_at(pier)), "the float dragged off the band (%s)" % _float_at(pier))
	await _until(func() -> bool: return panel.phase == "hook", REEL_S)
	_check(panel.phase == "hook", "the bite (%s)" % panel.phase)
	await _until(func() -> bool: return _framed(pier), SETTLE_S)
	_check(_framed(pier), "the bite frames the float again (%.1f px off, float at %s)" % [_off_frame(pier, panel.landing), _float_at(pier)])
	# One finger drags the view: the ground under it follows; no joystick, the player stays (a sure bite waits from here on).
	var stood: Vector3 = pier.actor.position
	var before := _float_at(pier)
	_drag(pier, from, from + Vector2(60, 40))
	var moved := _float_at(pier) - before
	_check(moved.distance_to(Vector2(60, 40)) < 2.0, "a drag moves the view with the finger (the float %s px, the finger (60, 40))" % moved)
	_check(pier._joy.is_zero_approx() and pier.actor.position.is_equal_approx(stood) and not pier.actor.mover.is_moving()
		and not pier._pad.arb.is_steering(), "… no joystick: the player stays where they fish")
	var held := _float_at(pier)
	await _wait(SETTLE_S)
	_check(_float_at(pier).distance_to(held) < 0.5, "the view stays where it was dragged (%s → %s)" % [held, _float_at(pier)])
	# Two fingers pinch about their centre, the farm's way.
	var centre := view * Vector2(0.5, 0.5)
	var ground = pier.ElasticZoom.ground_at(pier.cam, centre + Vector2(10, 0))
	_pinch(pier, centre, 80, 100)
	var apart: float = pier.cam.size
	var still: Vector2 = pier.cam.unproject_position(ground)
	_check(apart < normal * 0.9, "fingers apart bring the view closer (%.2f → %.2f)" % [normal, apart])
	_check(still.distance_to(centre + Vector2(10, 0)) < 1.0, "… about the fingers' centre (the ground there moved %.1f px)" % still.distance_to(centre + Vector2(10, 0)))
	_pinch(pier, centre, 100, 80)
	_check(absf(pier.cam.size - normal) < normal * 0.01, "fingers together take it back out (%.2f)" % pier.cam.size)
	for k in 6: _pinch(pier, centre, 60, 120)
	await _until(func() -> bool: return not pier._pinch.step(0.0), SETTLE_S)
	await process_frame
	_check(absf(pier.cam.size - normal * pier.VIEW_RANGE.x) < normal * 0.01,
		"a long pinch apart stops at %.2f× the walking view (%.2f)" % [pier.VIEW_RANGE.x, pier.cam.size / normal])
	for k in 12: _pinch(pier, centre, 120, 60)
	await _until(func() -> bool: return not pier._pinch.step(0.0), SETTLE_S)
	await process_frame
	_check(absf(pier.cam.size - normal * pier.VIEW_RANGE.y) < normal * 0.01,
		"a long pinch together stops at %.2f× the walking view (%.2f)" % [pier.VIEW_RANGE.y, pier.cam.size / normal])
	pier._pinch = pier.ElasticZoom.new(pier.ZOOM_RANGE.x, pier.ZOOM_RANGE.y)
	pier._set_zoom(1.0)
	# A drag far off: it gives past the screen and springs back with the player or the float on it.
	_drag(pier, from, from + Vector2(-1500, 0), 10)
	await _wait(SETTLE_S)
	_check(pier._look_out() <= 0.5, "dragged far off, the view springs back with the player or the float on the screen (%.1f px out)" % pier._look_out())
	# A double tap frames them again.
	var tap := view * Vector2(0.3, 0.5)
	for k in 2:
		_touch(pier, 0, tap, true)
		_touch(pier, 0, tap, false)
	await _until(func() -> bool: return _framed(pier), SETTLE_S)
	_check(_framed(pier) and pier.actor.position.is_equal_approx(stood) and panel.phase == "hook",
		"a double tap frames the player and the float again (%.1f px), nothing cast" % _off_frame(pier, panel.landing))
	# The bite still takes gestures; a drag under way when the reel starts ends, and the reel takes none.
	_drag(pier, from, from + Vector2(30, 0), 3, false)
	_check(pier._look and pier._pad.arb.is_active(), "the bite still takes a drag")
	panel.auto_play = true
	panel._hook()
	await _until(func() -> bool: return panel.phase == "playing", REPLY_S)
	await process_frame
	_check(panel.phase == "playing" and not pier._look and not pier._pad.arb.is_active() and not pier.fishing_look(),
		"the reel ends the drag under way and takes no gestures")
	await _until(func() -> bool: return _off_frame(pier, panel.landing) <= FRAMED_PX * 4, SETTLE_S)
	var focus: Vector3 = pier._focus
	var size: float = pier.cam.size
	_drag(pier, from, from + Vector2(-120, 60))
	_pinch(pier, centre, 60, 160)
	_check(pier._focus.distance_to(focus) < 0.2 and is_equal_approx(pier.cam.size, size) and not pier._look,
		"a drag or pinch on the reel does nothing (focus moved %.2f m, size %.2f → %.2f)" % [pier._focus.distance_to(focus), size, pier.cam.size])
	# The reel framed again after the drag before it (an eased pan); from there on the view holds.
	await _until(func() -> bool: return pier._focus.distance_to(pier.fishing_focus()) < 0.002, SETTLE_S)
	var stand: Vector3 = pier.actor.position
	var swing := {"frames": 0, "out": 0, "xs": [], "lo": Vector2.INF, "hi": -Vector2.INF}
	await _until(func() -> bool: return panel.phase != "playing", REEL_S, func() -> void:
		if panel.phase == "playing" and is_instance_valid(pier.view):
			var bob: Vector2 = pier.cam.unproject_position(pier.view.bobber_position)
			var at: Vector2 = pier.cam.unproject_position(stand)
			swing.frames += 1
			swing.xs.append(bob.x)
			swing.lo = swing.lo.min(at)
			swing.hi = swing.hi.max(at)
			if not panel.view_band().grow(4).has_point(bob): swing.out += 1)
	var xs: Array = swing.xs
	_check(swing.frames > 10 and swing.out == 0, "the reel keeps the swinging float in the band (%d of %d frames out, x %.0f–%.0f)"
		% [swing.out, swing.frames, xs.min() if not xs.is_empty() else 0.0, xs.max() if not xs.is_empty() else 0.0])
	# C-841 (the owner on SEN-C-817#20): no camera shake. The reel no longer follows the float's swing: the deck under
	# the player stays put on the screen while the float swings (it moved about 10 px with it).
	var shook: float = (swing.hi - swing.lo).length() if swing.frames > 0 else INF
	_check(shook <= SHAKE_PX, "the camera holds still through the reel (the deck moved %.2f px)" % shook)
	await _until(func() -> bool: return panel.phase == "result" and not panel.busy, REEL_S)
	_check(panel.phase == "result" and pier.fishing_look(), "the result takes gestures again (%s)" % panel.phase)
	# The panel closed: the view holds until the player walks.
	_drag(pier, from, from + Vector2(50, 0))
	var left: Vector3 = pier._focus
	await panel.close()
	await _wait(SETTLE_S)
	_check(not is_instance_valid(pier.view) and pier._focus.distance_to(left) < 0.01, "closed, the view holds where fishing left it (%.3f m)" % pier._focus.distance_to(left))
	var deck: Vector3 = pier.walkable_point(pier.entrance)
	_check(pier.tap_scene(pier.cam.unproject_position(deck)) or pier.actor.position.distance_to(deck) < 0.3, "a tap on the deck walks")
	await _until(func() -> bool: return not pier.actor.mover.is_moving(), WALK_S)
	await _wait(SETTLE_S * 2)
	var on: Vector2 = pier.cam.unproject_position(pier.actor.position)
	_check(not pier._parked and on.distance_to(view * 0.5) < view.x * 0.3, "walking, the view follows the player again (%s)" % on)
	await _drop(pier)
