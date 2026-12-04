extends Control
## Device QA entry for the pizza shift (C-439): the North Beach Pizzeria (parcel_pizzeria.tscn, C-438) on this checkout's
## own server, so the pizzaiolo's Work opens the shift (pizza_shift.tscn) and every call, hand-over and grade is the
## server's (SEN-C-437), not a stand-in. The server is server/tools/dynamicfarm_qa_server.ts on the desktop, reached
## through `adb reverse` (sensen/dynamic_farm/pizza_qa_server, default http://127.0.0.1:3975/v1); its control port
## (pizza_qa_control, default http://127.0.0.1:3976) puts the fresh farm at Lv2 (the pizzeria's level, SEN-Q-697).
## On start: a new email account, a claim in the starter zone, the first entry, Lv2; then the key opens the pizzeria.
## For a developer's run on a device: no map, no Mapbox; never the main scene of a delivered package.
##   cd server && PORT=3975 QA_CONTROL_PORT=3976 PARCEL_GEOMETRY=0 GOOGLE_CLIENT_IDS= pnpm exec tsx tools/dynamicfarm_qa_server.ts
##   adb reverse tcp:3975 tcp:3975 && adb reverse tcp:3976 tcp:3976
const RemoteStore = preload("res://modules/dynamic_farm/parcel_farm_remote_store.gd")
const ROOM := "res://scenes/dynamic_farm/parcel_pizzeria.tscn"
const SERVER_SETTING := "sensen/dynamic_farm/pizza_qa_server"
const CONTROL_SETTING := "sensen/dynamic_farm/pizza_qa_control"
const ZONE := "res://assets/farm/data/dynamic_farm_starter_zone.json"

var client: ApiClient
var control: ApiClient
var parcel := {}
var status: Label
var key: UiCommandButton

func _ready() -> void:
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("E7F0DF")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var col := VBoxContainer.new()
	col.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	col.custom_minimum_size = Vector2(280, 0)
	col.position = Vector2(-140, -60)
	col.add_theme_constant_override(&"separation", 12)
	add_child(col)
	status = UiKit.label("", UiTokens.STYLE_TYPE_CAPTION)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(status)
	key = UiCommandButton.new("North Beach Pizzeria")
	key.name = "Pizzeria"
	key.reason = "Starting…"
	key.activated.connect(_open)
	col.add_child(key)
	var base := str(ProjectSettings.get_setting(SERVER_SETTING, "http://127.0.0.1:3975/v1"))
	client = ApiClient.new(base, ApiClient.make_http_transport(self))
	control = ApiClient.new(str(ProjectSettings.get_setting(CONTROL_SETTING, "http://127.0.0.1:3976")), ApiClient.make_http_transport(self))
	_start.call_deferred()

func _say(text: String) -> void:
	status.text = text
	print("PIZZA_QA ", text)

func _start() -> void:
	var email := "pizza-qa-%d@example.com" % (Time.get_unix_time_from_system() * 1000.0)
	var r := await client.request("POST", "/auth/email/register", {"email": email, "password": "pizza qa pass", "display_name": "PizzaQa"})
	if not r.is_success(): return _say("register failed %d %s" % [r.status, r.json])
	client.token = str(r.json.token)
	var zone: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ZONE)).zones[0]
	var small: Array = zone.get("too_small", [])
	for id in zone.parcels:
		if small.has(id): continue
		var c := await client.request("POST", "/parcels/claim", {"dataset_version": zone.dataset_version, "parcel_id": id, "center": zone.parcels[id]})
		if c.is_success():
			parcel = {"parcel_id": str(id), "dataset_version": str(zone.dataset_version)}
			break
	if parcel.is_empty(): return _say("no parcel could be claimed")
	var store := RemoteStore.new(client, parcel.parcel_id, parcel.dataset_version)
	var entered: Dictionary = await store.enter()
	if not entered.get("ok", false): return _say("enter failed %s" % entered)
	var set := await control.request("POST", "/qa/test-save", {"set": {"level": 2}})
	if not set.is_success(): return _say("test save failed %d" % set.status)
	_say("%s · %s · Lv2" % [email, parcel.parcel_id])
	key.reason = ""

func _open() -> void:
	if parcel.is_empty(): return
	var router := get_node_or_null("/root/AppRouter")
	if router == null: return
	await router.open_instance(ROOM, {"store": RemoteStore.new(client, parcel.parcel_id, parcel.dataset_version),
		"parcel_id": parcel.parcel_id, "client": client})

func suspend() -> void:
	hide()

func resume() -> void:
	show()
