extends SceneTree
## C-338: bakes the farm quick bar's coloured Bag end (UiArt.BAG_END) from the grey bag, UiArt.tinted(SYS_BAG,
## bar/bagShade, bar/bagLight), pixel for pixel what the game used to make when the bar was first built. Made there, it
## read the grey bag back from the GPU, and on a phone that waits for every frame still being drawn: 0.4–1.1 s on the
## farm's cold entry (SEN-C-289 attachment-3147). Its import keeps the pixels as saved (lossless, no alpha-border fix),
## and tests/ui_kit/test_ui_quick_bar.gd checks the asset still equals the tint.
## Run after SYS_BAG or the two bag tokens change:  godot --headless --path . --script tools/ui/bake_bag_end.gd

func _initialize() -> void:
	var tinted := UiArt.tinted(UiArt.SYS_BAG, UiTokens.COLOR_BAR_BAG_SHADE, UiTokens.COLOR_BAR_BAG_LIGHT)
	if tinted == UiArt.SYS_BAG:
		push_error("The grey bag's pixels could not be read")
		quit(1)
		return
	var path := ProjectSettings.globalize_path(UiArt.BAG_END_PATH)
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var error := tinted.get_image().save_png(path)
	print("BAKED ", UiArt.BAG_END_PATH, " ", error_string(error))
	quit(0 if error == OK else 1)
