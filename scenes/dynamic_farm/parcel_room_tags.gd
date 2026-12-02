extends Control
## The names over the other players in a dynamic farm room (C-329; C-327 D-819 图 1 名牌, its README §2): a 22 high pill
## of `surface/tag` with the name in white 12 Bold, `elevation/e1`, at most 120 wide (cut with …), the same size on the
## screen however the view zooms (C-W6), 6 above the head. Only the others carry one, not the player. Past the crowd's
## eight animated rigs (OnlineCrowd.DETAIL_LIMIT) the simple figures' names are 11 at 0.8. Where two overlap the one nearer
## the camera (lower on the screen) lies over the other; none moves aside. The names are not translated; a player without
## one is P0's `Traveller 8c3f`. Display only: a tap goes through to the scene.
## The crowd (OnlineCrowd, with world_tags off) keeps where everyone is; this draws over the scene's camera.
const ParcelOnline = preload("res://modules/dynamic_farm/parcel_online.gd")
const H := 22.0
const MAX_W := 120.0
const PAD_X := 9.0
const ABOVE := 6.0
## The top of a head over the feet (P0Actor's).
const HEAD_M := 1.8
const SIMPLE_ALPHA := 0.8

var crowd: Node
var camera: Camera3D
## id → {tag: PanelContainer, label: Label, key: String}
var _tags := {}

func _init() -> void:
	name = "RoomTags"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _process(_dt: float) -> void:
	refresh()

## The tags placed over everyone the crowd shows now (each frame, after the crowd has stepped).
func refresh() -> void:
	var shown := {}
	if is_instance_valid(crowd) and is_instance_valid(camera) and is_visible_in_tree():
		var detailed := {}
		for entry: Dictionary in crowd.rigs:
			if int(entry.id) >= 0 and (entry.root as Node3D).visible: detailed[int(entry.id)] = true
		var order := []
		for id in crowd.actors:
			var actor: Dictionary = crowd.actors[id]
			if not actor.ready: continue
			var head: Vector3 = crowd.to_global(actor.position + Vector3.UP * HEAD_M)
			if camera.is_position_behind(head): continue
			var at := camera.unproject_position(head)
			var tag := _tag(int(id), actor.member, detailed.has(int(id)))
			var box: Vector2 = tag.tag.get_combined_minimum_size()
			tag.tag.size = box
			tag.tag.position = Vector2(roundf(at.x - box.x * 0.5), roundf(at.y - ABOVE - box.y))
			tag.tag.visible = true
			shown[int(id)] = true
			order.append([at.y, tag.tag])
		order.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
		for i in order.size(): move_child(order[i][1], i)
	for id in _tags.keys():
		if not shown.has(id):
			(_tags[id].tag as Control).queue_free()
			_tags.erase(id)

## The tag of `id` (made the first time), its text and size kept to the member's name and whether its figure animates.
func _tag(id: int, member: Dictionary, detailed: bool) -> Dictionary:
	if not _tags.has(id):
		var tag := PanelContainer.new()
		tag.name = "Tag%d" % id
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var box := UiStyleBox.make(UiTokens.COLOR_SURFACE_TAG, H * 0.5).with_margins(PAD_X, 0, PAD_X, 0)
		box.shadow_color = UiTokens.ELEVATION_E1_COLOR
		box.shadow_size = UiTokens.ELEVATION_E1_BLUR
		box.shadow_offset = Vector2(0, UiTokens.ELEVATION_E1_OFFSET_Y)
		tag.add_theme_stylebox_override(&"panel", box)
		var label := UiKit.label("", UiTokens.STYLE_C12_B, UiTokens.COLOR_TEXT_ON_DARK)
		label.name = "Name"
		label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.clip_text = true
		tag.add_child(label)
		add_child(tag)
		_tags[id] = {"tag": tag, "label": label, "key": ""}
	var t: Dictionary = _tags[id]
	var text := ParcelOnline.tag_text(member)
	var key := "%s|%s" % [text, detailed]
	if t.key != key:
		t.key = key
		var label: Label = t.label
		label.theme_type_variation = UiTokens.STYLE_C12_B if detailed else UiTokens.STYLE_C11_B
		label.text = text
		(t.tag as Control).modulate.a = 1.0 if detailed else SIMPLE_ALPHA
		var font := label.get_theme_font(&"font")
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size(&"font_size")).x
		label.custom_minimum_size = Vector2(minf(ceilf(width), MAX_W - PAD_X * 2.0), H)
		(t.tag as Control).reset_size()
	return t

## The name now over `id` ("" none shown), for tests.
func tag_of(id: int) -> String:
	return str(_tags[id].label.text) if _tags.has(id) and (_tags[id].tag as Control).visible else ""
