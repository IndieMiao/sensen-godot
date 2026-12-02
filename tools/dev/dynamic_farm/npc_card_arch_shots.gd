extends SceneTree
## SEN-C-369 review pictures on a desktop (not device evidence): Jasmine's and Scott's greeting cards in the Washington
## Square room (as outpost_shots.gd), the whole screen and a 3× close-up of each card, and how much of each keeper's
## figure (portrait pixels that are not the card backdrop) falls outside the portrait's arch. The arch's rule is written
## here too, so the same script shoots the revision before the mask:
##   xvfb-run godot --path . --rendering-driver opengl3 --resolution 360x800 \
##     --script res://tools/dev/dynamic_farm/npc_card_arch_shots.gd -- <new empty dir> <label>
## Prints NPC_ARCH lines (`who outside=<pixels> figure=<pixels> top=<first figure row>`) and writes <dir>/report.json.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const PARCEL := "p-shots"
const W := 96.0
const H := 112.0
const SKY := Color("e4f1ee")   # P0KeeperPortraits.CARD_SKY
var out := ""
var label := ""
var report := {}

func _initialize() -> void:
	_run.call_deferred()

func _wait(seconds: float) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until: await process_frame

func _screen() -> Image:
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()

## The arch: above the half circle's centre only the circle, below it the whole width.
static func in_arch(p: Vector2) -> bool:
	if p.x < 0.0 or p.x > W or p.y > H: return false
	return p.y >= W * 0.5 or p.distance_to(Vector2(W * 0.5, W * 0.5)) <= W * 0.5

## The card's 96 × 112 view of the portrait texture at its own resolution: figure pixels outside the arch.
func _measure(who: String, tex: Texture2D) -> void:
	var img := tex.get_image()
	var region := Rect2i(0, 0, img.get_width(), int(img.get_width() * H / W))
	var scale := W / img.get_width()
	var outside := 0
	var figure := 0
	var top := -1
	for y in region.size.y:
		for x in region.size.x:
			var c := img.get_pixel(x, y)
			if c.a < 0.05 or (absf(c.r - SKY.r) < 0.03 and absf(c.g - SKY.g) < 0.03 and absf(c.b - SKY.b) < 0.03): continue
			figure += 1
			if top < 0: top = y
			if not in_arch(Vector2(x + 0.5, y + 0.5) * scale): outside += 1
	report[who] = {"outside": outside, "figure": figure, "top_px_of_112": snappedf(top * scale, 0.1), "source": [img.get_width(), img.get_height()]}
	print("NPC_ARCH %s %s outside=%d figure=%d top=%.1f" % [label, who, outside, figure, top * scale])

func _card_shot(room: Node, npc: String, who: String) -> void:
	room.walk_to(npc)
	while not is_instance_valid(room.town): await process_frame
	await _wait(2.5)
	var town: Control = room.town
	var card: Control = town.card
	var tex: Texture2D = ParcelTownScript().portrait(ParcelTownScript().MARKET if who == "jasmine" else ParcelTownScript().CARPENTER)
	var screen := await _screen()
	screen.save_png(out.path_join("%s_%s_screen.png" % [label, who]))
	var rect := card.get_global_rect()
	var portrait := card.find_child("Portrait", false, false) as Control
	if portrait != null: rect = rect.merge(portrait.get_global_rect())
	rect = rect.grow(12).intersection(Rect2(Vector2.ZERO, screen.get_size()))
	var crop := screen.get_region(Rect2i(rect))
	crop.resize(crop.get_width() * 3, crop.get_height() * 3, Image.INTERPOLATE_NEAREST)
	crop.save_png(out.path_join("%s_%s_card_3x.png" % [label, who]))
	_measure(who, tex)
	report[who]["portrait_rect"] = [portrait.position.x, portrait.position.y, portrait.size.x, portrait.size.y] if portrait != null else []
	report[who]["masked"] = portrait != null and portrait.material != null
	town.close()
	await _wait(0.5)

func ParcelTownScript() -> GDScript: return load("res://scenes/dynamic_farm/parcel_town.gd")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	out = args[0]
	label = args[1] if args.size() > 1 else "shot"
	var store := LocalStore.new(PARCEL, out.path_join("save"))
	store._save(ParcelFarm.normalize({"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"crop_carrot": 2, "wood": 3}, "welcomed_at": 0}), 1)
	var room: Node3D = (load("res://scenes/dynamic_farm/parcel_outpost.tscn") as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": PARCEL, "met_path": out.path_join("save/met.json")})
	root.add_child(room)
	await _wait(2.0)
	await _card_shot(room, "npc_keeper", "jasmine")
	await _card_shot(room, "npc_sam", "scott")
	var f := FileAccess.open(out.path_join("%s_report.json" % label), FileAccess.WRITE)
	f.store_string(JSON.stringify(report, "  "))
	f.close()
	room.queue_free()
	print("NPC_ARCH_SHOTS done ", out)
	quit(0)
