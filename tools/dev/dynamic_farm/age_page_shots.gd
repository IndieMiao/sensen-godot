extends SceneTree
## C-531 review pictures (desktop render, not device evidence): the dynamic farm's first-launch age page as the map puts
## it up (age_first()), with nothing picked, a year picked, and Born in …?. The answer is kept in a scratch file only.
##   SENSEN_OFFLINE=1 xvfb-run -s "-screen 0 360x780x24" godot --path <project> --resolution 360x780 \
##     --rendering-driver opengl3 --script res://tools/dev/dynamic_farm/age_page_shots.gd -- <empty out dir>
const AgeGate := preload("res://modules/dynamic_farm/age_gate.gd")
class MapPage extends "res://scenes/dynamic_farm/dynamic_farm_map.gd":
	func _ready() -> void:
		_hud = Control.new(); add_child(_hud)

func _initialize() -> void: _run.call_deferred()

func _shot(out: String, name: String) -> void:
	for i in 12: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))
	print("SHOT ", name)

func _run() -> void:
	var out := OS.get_cmdline_user_args()[0] if not OS.get_cmdline_user_args().is_empty() else ""
	if out.is_empty(): push_error("usage: -- <out dir>"); quit(2); return
	ProjectSettings.set_setting(AgeGate.SETTING, true)   # off by default (SEN-Q-835 D4): on for the pictures
	AgeGate.record_path = OS.get_user_data_dir().path_join("c531_age_shots_%d.json" % OS.get_process_id())
	var page := MapPage.new(); root.add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	page.age_first()
	var age = page._age_page
	age.animate = false
	age.wheel.animate = false
	await _shot(out, "1-age-page")
	age.wheel.pick(2003)
	await _shot(out, "2-year-picked")
	age.go.activated.emit()
	await _shot(out, "3-born-in")
	age.confirm.move.activated.emit()
	await process_frame
	print("KEPT ", FileAccess.get_file_as_string(AgeGate.record_path))
	DirAccess.remove_absolute(AgeGate.record_path)
	quit(0)
