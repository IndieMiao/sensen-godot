extends SceneTree
## SEN-C-823: the map's hint capsule as the app first shows it ("Loading dynamic farm map…" while the account, the age
## answer and the native map are still on their way, before anything renders the hint again) stands on one line at a
## phone's width (1080 px = 360 logical), centred under the top row, not one letter per line in a tall strip; a longer
## line wraps by words inside the screen. Both packages: one that enters one's own farm (the hint alone) and the preview
## (with its second line).
const MapUi := preload("res://scenes/dynamic_farm/map_ui.gd")
const OWN_FARM := "sensen/dynamic_farm/own_farm"
const LOADING := "Loading dynamic farm map…"
## The map page with only its UI built: what the player sees before the map's first render.
class Opening extends "res://scenes/dynamic_farm/dynamic_farm_map.gd":
	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_build_ui()
var checked := 0
var failed := 0
func _initialize() -> void: _run.call_deferred()
func check(value: bool, label: String) -> void:
	checked += 1
	if not value: failed += 1
	print("PASS " if value else "FAIL ", label)
func _frames(n: int) -> void:
	for i in n: await process_frame
func _one_line(l: Label, name: String) -> void:
	var font := l.get_theme_font("font")
	var text_w := font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, l.get_theme_font_size("font_size")).x
	check(l.get_line_count() == 1 and l.size.x >= text_w,
		"%s: '%s' on one line as wide as its text (%d lines, %.1f for %.1f)" % [name, l.text, l.get_line_count(), l.size.x, text_w])
func _run() -> void:
	var was := root.size
	var own_was: Variant = ProjectSettings.get_setting(OWN_FARM, false)
	root.size = Vector2i(360, 781) # a 1080 × 2344 phone at the project's 360-wide stretch
	await _frames(1)
	for own in [true, false]:
		var name := "own farm" if own else "preview"
		ProjectSettings.set_setting(OWN_FARM, own)
		var page := Opening.new(); root.add_child(page)
		await _frames(3)
		var hint: PanelContainer = page._hint
		var line: Label = page._message
		var rect := hint.get_global_rect()
		var middle: float = page._top.get_global_rect().get_center().x
		check(hint.visible and line.text == LOADING and (page._preview_note == null) == own,
			"%s: the opening hint says '%s' (%s)" % [name, LOADING, line.text])
		_one_line(line, name)
		if not own: _one_line(page._preview_note, name)
		var rows := 1 if own else 2
		check(rect.size.x > 2.0 * rect.size.y and rect.size.y < (rows + 1) * MapUi.HINT_H,
			"%s: a wide capsule of %d line(s), not a strip one letter wide (%s)" % [name, rows, rect.size])
		check(absf(rect.get_center().x - middle) < 1.0 and rect.position.x >= 0.0 and rect.end.x <= root.size.x,
			"%s: centred under the top row and inside the screen (%s, middle %.1f)" % [name, rect, middle])
		# A line longer than the screen wraps by words, still inside the screen, never a letter per line.
		var long := "The map could not reach the parcel service just now; it will keep trying while this page stays open."
		page._set_hint(long)
		await _frames(3)
		rect = hint.get_global_rect()
		var lines := line.get_line_count()
		check(lines > 1 and lines < long.split(" ").size() / 2, "%s: a long line wraps by words (%d lines)" % [name, lines])
		check(rect.position.x >= 0.0 and rect.end.x <= root.size.x and absf(rect.get_center().x - middle) < 1.0,
			"%s: and stays centred inside the screen (%s)" % [name, rect])
		page.queue_free(); await _frames(1)
	ProjectSettings.set_setting(OWN_FARM, own_was)
	root.size = was
	print("MAP_LOADING_HINT checks=", checked, " failures=", failed)
	quit(1 if failed else 0)
