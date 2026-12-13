extends SceneTree
## SEN-C-754 review pictures on a desktop (not device evidence): the dynamic farm's profile with the `My parcels` row
## and the skill cards (farm Lv1: Ranching, Fishing, Cooking and Crafting not open yet; farm Lv7 with some experience:
## Foraging and Mining shown), and Scott's upgrade sheet for Lv1 → Lv2 (crops) and Lv2 → Lv3 (eggs, any fish, Farming
## and Ranching levels, What changes with Cooking opening). Run in a window (headless draws nothing), e.g. under Xvfb:
##   xvfb-run -a -s "-screen 0 1080x2400x24" godot --path <project> --rendering-driver opengl3 --resolution 390x844 \
##     --script res://tools/dev/dynamic_farm/skills_c754_shots.gd -- <new empty dir>
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const RulesSource = preload("res://modules/dynamic_farm/parcel_rules_source.gd")
var out := ""

func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0] if not args.is_empty() else ""
	if out.is_empty() or (DirAccess.dir_exists_absolute(out) and not DirAccess.get_files_at(out).is_empty()):
		push_error("give a new empty directory")
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(out)
	_run.call_deferred()

func _farm(level: int, xp: Dictionary, bag := {}, coins := 0) -> Dictionary:
	var s := ParcelFarm.empty_state()
	s.level = level
	s.bag = bag
	s.coins = coins
	s.skills = {"xp": xp, "firsts": []}
	s.pizza = {"level": 3, "xp": 45.0}
	return s

func _shot(node: Control, name: String) -> void:
	root.add_child(node)
	for i in 30: await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	img.save_png(out.path_join(name))
	print("SHOT ", out.path_join(name), " ", img.get_size())
	node.queue_free()
	await process_frame

func _profile(farm: Dictionary) -> Control:
	var Page = load("res://scenes/dynamic_farm/parcel_profile_page.gd")
	var view := {"profile": {"name": "Ada"}, "home": {"name": "Your Home", "status": "Carrot ready", "ready": true},
		"parcels": {"count": 1}, "skills": Skills.cards(ParcelFarm.rules(), RulesSource.raw(), farm)}
	var page: Control = Page.new(view)
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	return page

func _sheet(farm: Dictionary) -> Control:
	var host := Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("6E8F5A")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.add_child(bg)
	var sheet: Control = load("res://scenes/dynamic_farm/parcel_upgrade.gd").new(farm)
	host.add_child(sheet)
	return host

func _run() -> void:
	UiMotion.reduced = true
	await _shot(_profile(_farm(1, {"farming": 30.0})), "1-profile-lv1.png")
	var veteran := _farm(7, {"farming": 900.0, "ranching": 520.0, "foraging": 140.0, "fishing": 120.0, "cooking": 300.0, "crafting": 25.0, "mining": 45.0})
	var page := _profile(veteran)
	await _shot(page, "2-profile-lv7.png")
	var page2 := _profile(veteran)
	root.add_child(page2)
	for i in 10: await process_frame
	var scroll: ScrollContainer = page2.find_child("Scroll", true, false)
	if scroll != null: scroll.scroll_vertical = 600
	root.remove_child(page2)
	await _shot(page2, "3-profile-lv7-skills.png")
	await _shot(_sheet(_farm(1, {}, {"crop_carrot": 5, "crop_wheat": 2}, 60)), "4-upgrade-lv1-lv2.png")
	await _shot(_sheet(_farm(2, {"farming": 80.0, "ranching": 20.0}, {"egg": 6, "fish_carp": 1, "fish_perch": 1}, 310)), "5-upgrade-lv2-lv3.png")
	quit(0)
