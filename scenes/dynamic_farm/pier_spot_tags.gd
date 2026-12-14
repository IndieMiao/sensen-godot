extends Control
## SEN-C-796 (R40 / R50, C-748 final §12): the pier's ten fishing spots (the rules' `fishing.spots`), each a small sign over the
## middle of its stretch of edge: a fish and `Lv7 Deep Water` when it is open to this save, a lock and the same words, dimmed,
## while the Fishing level or the rod is short (ParcelFishing.spot_lack, the server's rule). The words are the spot's level and
## name only; why a locked one is locked is the cast's refusal (`Fishing Lv7 needed`, `Carbon Rod needed`). Signs lie on the
## scene under the other players' names and the hints; off the screen or behind the camera they are not drawn, and the pier
## hides them all while the fishing panel is up. Names are copy for PM under C-45 (LOCK-23 English).
const Fishing = preload("res://modules/dynamic_farm/parcel_fishing.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const FISH_ICON := preload("res://assets/ui/icons/lucide/fish.svg")
const LOCK_ICON := preload("res://assets/ui/icons/lucide/lock-keyhole.svg")
## The spots' names (C-45 copy, ids as the rules have them).
const NAMES := {"dock": "Dock", "spinner_point": "Spinner Point", "mackerel_run": "Mackerel Run", "deep_water": "Deep Water",
	"night_rail": "Night Rail", "reed_corner": "Reed Corner", "worm_bank": "Worm Bank", "deep_channel": "Deep Channel",
	"eel_rocks": "Eel Rocks", "salmon_point": "Salmon Point"}
const TAG_H := 24.0
const PAD := 8.0
const ICON_PX := 14.0
const GAP := 4.0
const FONT := 12
## A locked sign's opacity.
const LOCKED_ALPHA := 0.72
## How far over the deck the sign stands (metres).
const LIFT_M := 0.35

## id → {tag (PanelContainer), anchor (Vector3, the pier's local space), open (bool)}
var signs := {}

static func name_of(id: String) -> String:
	return str(NAMES.get(id, id.capitalize()))

## The words on a spot's sign.
static func text_of(sp: Dictionary) -> String:
	return "Lv%d %s" % [int(sp.fishing), name_of(str(sp.id))]

## How far out over the water from the rail a sign stands (metres), so it never covers the player on the deck.
const OUT_M := 0.9

## Where a spot's sign stands (x, z in the pier's local metres): off the middle of its zone, OUT_M past the nearest water's
## edge (`water`: the rules' water_polygon; the middle itself without it).
static func anchor_of(sp: Dictionary, water: Array = []) -> Vector2:
	var sum := Vector2.ZERO
	for p in sp.zone: sum += Vector2(float(p[0]), float(p[1]))
	var mid := sum / float((sp.zone as Array).size())
	if water.size() < 3: return mid
	var best := Vector2.INF
	for i in water.size():
		var a := Vector2(float(water[i - 1][0]), float(water[i - 1][1]))
		var b := Vector2(float(water[i][0]), float(water[i][1]))
		var q := Geometry2D.get_closest_point_to_segment(mid, a, b)
		if best == Vector2.INF or q.distance_squared_to(mid) < best.distance_squared_to(mid): best = q
	var way := best - mid
	return best + way.normalized() * OUT_M if way.length() > 0.001 else mid

func _init() -> void:
	name = "SpotTags"
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## Builds the signs for the rules' spots; `deck_y` is the deck's height in the pier's space.
func setup(f: Dictionary, deck_y: float) -> void:
	for id in signs: (signs[id].tag as Control).queue_free()
	signs.clear()
	for sp: Dictionary in f.get("spots", []):
		var at := anchor_of(sp, f.get("pier", {}).get("water_polygon", []))
		var tag := _tag(str(sp.id), text_of(sp))
		signs[sp.id] = {"tag": tag, "anchor": Vector3(at.x, deck_y + LIFT_M, at.y), "open": true}

## Open or locked for this save (its Fishing level, the best rod in its bag).
func refresh(rule_set: Dictionary, farm: Dictionary) -> void:
	var f: Dictionary = rule_set.get("fishing", {})
	var level := Skills.level(rule_set, farm, "fishing")
	var rod := Fishing.best_rod(f, farm.get("bag", {}))
	for sp: Dictionary in f.get("spots", []):
		if not signs.has(sp.id): continue
		var open := Fishing.spot_lack(f, sp, level, str(rod.get("id", ""))).is_empty()
		var s: Dictionary = signs[sp.id]
		s.open = open
		var tag: PanelContainer = s.tag
		(tag.get_node("Row/Icon") as TextureRect).texture = FISH_ICON if open else LOCK_ICON
		tag.modulate.a = 1.0 if open else LOCKED_ALPHA

func is_open(id: String) -> bool:
	return bool(signs.get(id, {}).get("open", false))

## One frame: each sign over its anchor seen through `cam` from `space` (the pier's node); `hidden` takes them all down.
func step(space: Node3D, cam: Camera3D, hidden := false) -> void:
	var area := get_viewport_rect()
	for id in signs:
		var s: Dictionary = signs[id]
		var tag: Control = s.tag
		var world := space.to_global(s.anchor) if space != null else s.anchor as Vector3
		var show := not hidden and cam != null and not cam.is_position_behind(world)
		if show:
			var at := cam.unproject_position(world)
			show = area.grow(40.0).has_point(at)
			if show:
				tag.reset_size()   # its theme's metrics are only right once it is in the tree
				tag.position = Vector2(roundf(at.x - tag.size.x * 0.5), roundf(at.y - tag.size.y))
		tag.visible = show

func _tag(id: String, text: String) -> PanelContainer:
	var t := PanelContainer.new()
	t.name = "Spot_%s" % id
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var box := StyleBoxFlat.new()
	box.bg_color = UiTokens.COLOR_SURFACE_RAISED
	box.set_corner_radius_all(int(TAG_H * 0.5))
	box.border_color = UiTokens.COLOR_BORDER
	box.set_border_width_all(1)
	box.content_margin_left = PAD
	box.content_margin_right = PAD + 2.0
	box.content_margin_top = 0
	box.content_margin_bottom = 0
	box.shadow_color = UiTokens.ELEVATION_E1_COLOR
	box.shadow_size = int(UiTokens.ELEVATION_E1_BLUR * 0.5)
	box.shadow_offset = Vector2(0, UiTokens.ELEVATION_E1_OFFSET_Y)
	t.add_theme_stylebox_override(&"panel", box)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override(&"separation", int(GAP))
	t.add_child(row)
	var icon := UiKit.icon(FISH_ICON, ICON_PX)
	icon.name = "Icon"
	icon.modulate = UiTokens.COLOR_TEXT_SECONDARY
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(icon)
	var label := UiKit.label(text, UiTokens.STYLE_TYPE_LABEL, UiTokens.COLOR_TEXT)
	label.name = "Name"
	label.add_theme_font_size_override(&"font_size", FONT)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size = Vector2(ceilf(label.get_theme_font(&"font").get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT).x), TAG_H)
	label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	row.add_child(label)
	add_child(t)
	t.size = Vector2.ZERO
	t.reset_size()
	return t
