extends Control
## Emulator QA entry for the pizza bench's trays (SEN-C-449): one key opens the pizza shift (pizza_shift.tscn) through
## AppRouter on a stand-in for the server's pizza commands whose bell always brings the order asking for the most trays
## the rules allow (a veteran's, 11: cream, three toppings and both seasonings on one half, three other toppings on the
## other), so the trays too many for one row (two rows since C-499) can be looked at and dragged from with real touches. Only opening the
## shop (SEN-C-478's pizza_open) and letting the customer go are answered; the grade is never worked out here. No map,
## server, account or network.
## Staged only by tools/dev/dynamic_farm/gather_qa_apk.sh with GATHER_QA_ENTRY=pizzatrays; never the main scene of a
## delivered package.
const SCENE := "res://scenes/dynamic_farm/pizza_shift.tscn"
const MOST_TRAYS := {"look_seed": 2919301147, "personality": "regular", "critic": false, "vague": false, "asked": false, "split": true,
	"halves": {"L": {"sauce": "cream", "cheese": true, "toppings": {"pepperoni": "normal", "mushroom": "normal", "corn": "normal"},
		"season": ["chili", "herbs"]}, "R": {"sauce": "tomato", "cheese": true, "toppings": {"pepper": "normal", "onion": "normal",
		"olive": "normal"}, "season": []}}, "bake": 2, "slices": 6, "special": "corn", "difficulty": 11}

## The stand-in: one farm in memory, past 50 customers (the veteran band), Energy for a few calls.
class StandIn extends RefCounted:
	var farm := {}
	var version := 1
	func _init() -> void:
		farm = {"v": 1, "level": 3, "coins": 100, "bag": {}, "energy": {"value": 100, "at": _now(), "rested_on": null},
			"pizza": {"seq": 0, "order": null, "served": 50, "perfect_streak": 0, "recent": [],
				"day": {"key": null, "critic": 0}, "last": null, "sig": 0}}
	func _now() -> int: return int(Time.get_unix_time_from_system() * 1000.0)
	func _reply(ok: bool, code := "") -> Dictionary:
		return {"ok": ok, "code": code, "index": 0, "farm": farm.duplicate(true), "farm_version": version, "server_time": _now()}
	func read() -> Dictionary:
		return _reply(true)
	func send(base: int, commands: Array) -> Dictionary:
		if base != version: return _reply(false, "VERSION_CONFLICT")
		var p: Dictionary = farm.pizza
		var before: Dictionary = farm.duplicate(true)
		for c: Dictionary in commands:
			var refused := ""
			match str(c.get("type", "")):
				"pizza_open":
					if p.order != null: refused = "SHIFT_OPEN"
					else:
						farm.energy.value = int(farm.energy.value) - 40
						p.seq = int(p.seq) + 1
						var o: Dictionary = MOST_TRAYS.duplicate(true)
						o.id = p.seq
						o.at = _now()
						p.order = o
				"pizza_talk":
					# SEN-C-504: when the customer started ordering (the page sends it with the next command too).
					if p.order == null: refused = "NO_ORDER"
					elif not p.order.has("talk_ms"): p.order.talk_ms = clampi(mini(int(c.at_ms), _now() - int(p.order.at)), 0, 12000)
				"pizza_drop":
					if p.order == null: refused = "NO_ORDER"
					else: p.order = null
				_:
					refused = "QA_STAND_IN"
			if refused != "":
				farm = before
				return _reply(false, refused)
		version += 1
		return _reply(true)

func _ready() -> void:
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("E7F0DF")
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var key := UiCommandButton.new("Pizza bench")
	key.name = "PizzaBench"
	key.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	key.custom_minimum_size = Vector2(280, 0)
	key.position = Vector2(-140, -24)
	key.activated.connect(_open)
	add_child(key)

func _open() -> void:
	var router := get_node_or_null("/root/AppRouter")
	if router == null: return
	await router.open_instance(SCENE, {"store": StandIn.new(), "parcel_id": "p-qa-trays"})

func suspend() -> void:
	hide()

func resume() -> void:
	show()
