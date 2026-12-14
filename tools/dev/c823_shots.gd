extends SceneTree
## SEN-C-823 review captures: the map page as the app first shows it, its UI only (no account, no native map: black
## behind it, as on the phone before the map draws), drawn at a 1080 × 2344 phone's pixels (360 × 781 logical, the
## project's stretch) in an offscreen viewport, so a smaller desktop screen does not clip it. The hint capsule reads
## "Loading dynamic farm map…" on one line; own_farm is the package that enters one's own farm (the owner's), preview
## the one with the second line.
##   godot --path . --script res://tools/dev/c823_shots.gd -- <out_dir>
class Opening extends "res://scenes/dynamic_farm/dynamic_farm_map.gd":
	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_build_ui()

const OWN_FARM := "sensen/dynamic_farm/own_farm"
const PHONE := Vector2i(1080, 2344)
const LOGICAL := Vector2i(360, 781)
var out := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if args.size() > 0 else "user://c823_shots"
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()

func _run() -> void:
	TranslationServer.set_locale("en")
	UiMotion.reduced = true
	for own in [true, false]:
		ProjectSettings.set_setting(OWN_FARM, own)
		var view := SubViewport.new(); view.size = PHONE
		view.size_2d_override = LOGICAL; view.size_2d_override_stretch = true
		view.render_target_update_mode = SubViewport.UPDATE_ALWAYS; root.add_child(view)
		var back := ColorRect.new(); back.color = Color.BLACK; back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		view.add_child(back)
		var page := Opening.new(); view.add_child(page)
		for i in 6: await process_frame
		await RenderingServer.frame_post_draw
		var name := "c823_loading_hint_%s" % ("own_farm" if own else "preview")
		var img := view.get_texture().get_image()
		img.save_png(out.path_join(name + ".png"))
		print("SHOT ", name, " ", img.get_size(), " hint ", page._hint.get_global_rect(), " lines ", page._message.get_line_count())
		view.queue_free()
		await process_frame
	quit()
