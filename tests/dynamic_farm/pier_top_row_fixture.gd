extends RefCounted
## C-645: the pier's top row as laid out now, for test_parcel_pier and test_parcel_pier_online. Returns [ok, label] pairs:
## every shown key (Back, the people pill, the place, the Energy capsule and, while the fishing panel is open, its Stop
## key X) whole on the screen and clear of the others; the Energy number whole inside its capsule; the clay links meeting
## the place's edge, not under it; the place cut with … only when its line does not fit.

static func checks(pier: Node, label: String) -> Array:
	var out := []
	var screen_w: float = pier.get_viewport().get_visible_rect().size.x
	var top: Control = pier._top
	var energy: UiEnergyChip = pier.energy_chip
	var keys := {}   # name → its drawn rect
	keys["Back"] = (top.get_node("Back") as Control).get_global_rect()
	var slot: Control = top.get_node("PeopleSlot")
	if slot.visible: keys["People"] = (pier.people_pill as Control).get_global_rect()
	var place: Control = top.get_node("Place")
	keys["Place"] = place.get_global_rect()
	if energy.is_visible_in_tree(): keys["Energy"] = energy.visual_rect()
	var stop: Control = pier.panel._close_button
	if pier.panel.visible and stop.visible: keys["Stop"] = stop.get_global_rect()
	var names: Array = keys.keys()
	var clear := true
	var on_screen := true
	for i in names.size():
		var r: Rect2 = keys[names[i]]
		if r.position.x < UiTokens.SIZE_SCREEN_EDGE - 4.5 or r.end.x > screen_w - UiTokens.SIZE_SCREEN_EDGE + 0.5: on_screen = false
		for j in range(i + 1, names.size()):
			var o: Rect2 = keys[names[j]]
			if r.intersects(o) and r.intersection(o).get_area() > 0.25: clear = false
	var shape := PackedStringArray()
	for n in names: shape.append("%s %.0f–%.0f" % [n, (keys[n] as Rect2).position.x, (keys[n] as Rect2).end.x])
	out.append([on_screen, "C-645 %s: every key of the top row on the %d px screen (%s)" % [label, screen_w, ", ".join(shape)]])
	out.append([clear, "C-645 %s: … none over another (%s)" % [label, ", ".join(shape)]])
	if pier.panel.visible:
		var row: Rect2 = keys["Place"]
		var at: Rect2 = keys.get("Stop", Rect2())
		out.append([keys.has("Stop") and absf(at.get_center().y - row.get_center().y) <= 1.0 and absf(at.end.x - (screen_w - UiTokens.SIZE_SCREEN_EDGE)) <= 0.5,
			"C-645 %s: fishing, the Stop key at the row's right end, centred on it (%s)" % [label, at]])
	# The place's two lines as drawn at their laid-out width: a line too long for it ends with …, however few letters are
	# left (Godot's plain TRIM_ELLIPSIS drops the … under 6: `Aqua`, `San Fr` fishing at 360 with the pill); one that fits
	# is whole.
	var capsule := place as UiGlassCapsule
	for l: Label in [capsule.label(), capsule.detail_label()]:
		var font := l.get_theme_font(&"font")
		var font_size := l.get_theme_font_size(&"font_size")
		var box := l.get_theme_stylebox(&"normal")
		var room := l.size.x - (box.get_margin(SIDE_LEFT) + box.get_margin(SIDE_RIGHT) if box != null else 0.0)
		var line := TextLine.new()
		line.add_string(l.text, font, font_size)
		line.width = room
		line.text_overrun_behavior = l.text_overrun_behavior
		line.get_size()   # shapes and trims it
		var ts := TextServerManager.get_primary_interface()
		var cut := ts.shaped_text_get_trim_pos(line.get_rid())
		var dots := ts.shaped_text_get_ellipsis_pos(line.get_rid())
		var whole := font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		out.append([(cut < 0 and dots < 0 and whole <= room + 0.5) or (cut >= 0 and dots >= 0),
			"C-645 %s: the place line `%s` whole or cut with … (%.0f in %.0f: cut at %d, … at %d)" % [label, l.text, whole, room,
				cut, dots]])
	if keys.has("Energy"):
		var value: Label = energy.value_label
		var whole: float = value.get_theme_font(&"font").get_string_size(value.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			value.get_theme_font_size(&"font_size")).x
		var v: Rect2 = value.get_global_rect()
		var face: Rect2 = keys["Energy"]
		out.append([value.size.x >= whole - 0.5 and v.position.x >= face.position.x and v.position.x + whole <= face.end.x
			and not (keys.has("Stop") and (keys["Stop"] as Rect2).intersects(Rect2(v.position, Vector2(whole, v.size.y)))),
			"C-645 %s: the Energy number `%s` whole inside its capsule (%.0f–%.0f in %.0f–%.0f)" % [label, value.text, v.position.x,
				v.position.x + whole, face.position.x, face.end.x]])
		var links := energy.get_global_rect().position.x - UiEnergyChip.LINK_REACH
		out.append([links >= (keys["Place"] as Rect2).end.x - 0.5,
			"C-645 %s: the clay links start at the place's edge, not under it (%.1f, place ends %.1f)" % [label, links, (keys["Place"] as Rect2).end.x]])
	return out
