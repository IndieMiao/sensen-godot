extends Control
## Emulator QA entry for the parcel's trading loop (C-149): a plain stand-in for the map with two keys, the Washington
## Square room (parcel_outpost.tscn: Jasmine's counter) and the player's own parcel (dynamic_farm_host.tscn), both opened
## through AppRouter as the map opens them and both on the same device save (`sensen/dynamic_farm/local_farm_save`).
## The parcel is `sensen/dynamic_farm/qa_parcel`. On first start, when the parcel has no save yet, it is saved as the
## card's problem state: welcomed, the hoe and 2 carrots, no seeds left (C-137#4). No map, server, account or network.
## Staged only by tools/dev/dynamic_farm/gather_qa_apk.sh with GATHER_QA_ENTRY=trade; never the main scene of a delivered package.
## C-152's level_loop_qa.gd starts from its own save and status line on the same entry.
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const FarmWarmup = preload("res://modules/dynamic_farm/farm_warmup.gd")
const LoadingLayer = preload("res://modules/ui/loading_overlay.gd")
const HOST := "res://scenes/dynamic_farm/dynamic_farm_host.tscn"
const ROOM := "res://scenes/dynamic_farm/parcel_outpost.tscn"
const PARCEL_SETTING := "sensen/dynamic_farm/qa_parcel"
## C-211: the design's 减少动效 switch for a QA recording (gather_qa_apk.sh GATHER_QA_REDUCED_MOTION=1). C-678: it turns on
## the same UiMotion.reduced as the player's Settings switch, for this run only (nothing saved); off, the saved choice stands.
const REDUCED_SETTING := "sensen/dev/reduced_motion"
## C-211: slow motion for an emulator recording (GATHER_QA_TIME_SCALE=0.2): the software-rendered emulator draws a few
## frames a second, too few for a 160 ms fade; everything (tweens, timers, walking) runs at this rate.
const TIME_SCALE_SETTING := "sensen/dev/time_scale"
const START_BAG := {"hoe_starter": 1, "crop_carrot": 2}

var farm := {}
var _status: Label

func _ready() -> void:
	if bool(ProjectSettings.get_setting(REDUCED_SETTING, false)): UiMotion.reduced = true
	Engine.time_scale = float(ProjectSettings.get_setting(TIME_SCALE_SETTING, 1.0))
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("E7F0DF")   # the map's occlusion colour
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var path := str(ProjectSettings.get_setting(PARCEL_SETTING, ""))
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path)) if not path.is_empty() else null
	if not raw is Dictionary:
		push_error("QA parcel missing: " + path)
		return
	farm = raw
	var store := LocalStore.new(str(farm.block_id))
	if not FileAccess.file_exists(store._path): store._save(ParcelFarm.normalize(start_save()), 1)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	box.custom_minimum_size = Vector2(280, 0)
	box.position = Vector2(-140, -80)
	box.add_theme_constant_override(&"separation", 16)
	add_child(box)
	_status = UiKit.label("", UiTokens.STYLE_C14_XB)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_status)
	var town := UiCommandButton.new("Washington Square")
	town.name = "Town"
	town.activated.connect(_open.bind(ROOM))
	box.add_child(town)
	var mine := UiCommandButton.new("Enter my farm", UiCommandButton.Kind.SECONDARY)
	mine.name = "Farm"
	mine.activated.connect(_open.bind(HOST))
	box.add_child(mine)
	_refresh()
	FarmWarmup.start() # C-352: as the map starts it once it shows

## The parcel's save on first start.
func start_save() -> Dictionary:
	return {"v": 1, "house": null, "cleared": [], "tilled": [], "crops": {}, "bag": START_BAG,
		"welcomed_at": int(Time.get_unix_time_from_system() * 1000.0)}

## The save's coins and seeds, read again on each return (QA only; the map has no such line).
func status(f: Dictionary) -> String:
	return "QA · %d coins · %d seeds · %d carrots" % [int(f.get("coins", 0)), int(f.get("bag", {}).get("seed_carrot", 0)),
		int(f.get("bag", {}).get("crop_carrot", 0))]

func _refresh() -> void:
	var saved: Dictionary = LocalStore.new(str(farm.block_id)).read()
	_status.text = status(saved.get("farm", {}))

func _open(path: String) -> void:
	var router := get_node_or_null("/root/AppRouter")
	if router == null: return
	await router.open_instance(path, open_args(path))

## What AppRouter.open_instance gets for the room or the parcel. C-366: their loading layer in English, as the map asks
## for it (dynamic_farm_map._open_scene, C-144), so on a 中文 phone AppRouter's layer says Loading... like the parcel's own
## layer after it, not 正在加载… for its first frame.
func open_args(path: String) -> Dictionary:
	var block := str(farm.block_id)
	var args := {"store": LocalStore.new(block), "parcel_id": block} if path == ROOM \
		else {"farm": farm, "dataset": farm.dataset_version, "block_id": block, "own_parcel": true}
	args[LoadingLayer.ENGLISH_UI] = true
	return args

func suspend() -> void:
	hide()

func resume() -> void:
	show()
	_refresh()
