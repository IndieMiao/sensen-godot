extends Control
## C-287 (SEN-C-285 playtest G03, G09): the guide's arrow over what its step is about (the ripe crop to walk up to, the
## tree or rock to gather), drawn on the farming UI at the point's screen position. On screen it points down at it and
## bobs; off screen it waits at the edge of `bounds` turned towards it. Takes no touches. Reduced motion: no bob.
## The arrow's geometry and bob are constants here (no token for a world pointer yet).

## Arrow, tip at the origin pointing down: head width, head height, shaft width and length.
const HEAD_W := 26.0
const HEAD_H := 15.0
const SHAFT_W := 11.0
const SHAFT_H := 13.0
const OUTLINE := 2.5
## How high the arrow bobs (px) and how long one bob takes (s).
const BOB_PX := 7.0
const BOB_S := 0.9
## The arrow's tip stays this far inside `bounds` when it waits at the edge.
const EDGE_IN := 24.0
const FILL := UiTokens.COLOR_ACTION_CLAY_SPARKLE
const EDGE := UiTokens.COLOR_ACTION_CLAY_PILL_SHORT

## Where the arrow points, in this control's parent's coordinates, and whether that point is inside `bounds` (QA).
var target := Vector2.ZERO
var on_screen := true
var _clock := 0.0

func _init() -> void:
	name = "GuidePointer"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

## Points at `at`; `bounds` is the part of the screen the arrow keeps to (the top bar and the quick bar left out).
func point_at(at: Vector2, bounds: Rect2) -> void:
	target = at
	var inner := bounds.grow(-EDGE_IN) if bounds.size.x > EDGE_IN * 2.0 and bounds.size.y > EDGE_IN * 2.0 else bounds
	on_screen = inner.has_point(at)
	if on_screen:
		position = at
		rotation = 0.0
	else:
		var tip := Vector2(clampf(at.x, inner.position.x, inner.end.x), clampf(at.y, inner.position.y, inner.end.y))
		position = tip
		rotation = (at - tip).angle() - PI * 0.5
	visible = true
	queue_redraw()

func _process(delta: float) -> void:
	if not visible or UiMotion.reduced: return
	_clock = fmod(_clock + delta, BOB_S)
	queue_redraw()

func _draw() -> void:
	var lift := 0.0 if UiMotion.reduced else absf(sin(_clock / BOB_S * PI)) * BOB_PX
	var up := Vector2(0, -2.0 - lift)
	var points := PackedVector2Array([Vector2(0, 0), Vector2(-HEAD_W * 0.5, -HEAD_H), Vector2(-SHAFT_W * 0.5, -HEAD_H),
		Vector2(-SHAFT_W * 0.5, -HEAD_H - SHAFT_H), Vector2(SHAFT_W * 0.5, -HEAD_H - SHAFT_H), Vector2(SHAFT_W * 0.5, -HEAD_H),
		Vector2(HEAD_W * 0.5, -HEAD_H)])
	for i in points.size(): points[i] += up
	draw_colored_polygon(points, FILL)
	var ring := points.duplicate()
	ring.append(points[0])
	draw_polyline(ring, EDGE, OUTLINE, true)
