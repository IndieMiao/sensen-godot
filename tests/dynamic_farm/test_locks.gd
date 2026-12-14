extends SceneTree
## SEN-C-818 (design SEN-C-799 v4, owner SEN-Q-1290 A, SEN-Q-1284): a player-set lock on how many of an item stay in the bag.
## - the rules on the client (parcel_farm.gd) against the server on the shared cases (fixtures/lock_cases.json, also run by
##   server/test/parcels/locks.test.ts): set_lock on what Jasmine buys, 0 to the rules' lock_max whatever is held; sell takes only
##   the unlocked part (LOCKED); other uses ignore the lock; the save's locks read as the server reads them;
## - the bag slot: a holdable slot held 450 ms (GestureArbiter CELL `lift`) emits held() and no tap; a quick release is the tap;
##   moving past the slop first or a scroll taking it is neither; a slot that is not holdable never holds; the lock pill;
## - the stepper: min_value (0 for an edit), held ends step on, a held end's release does not step once more;
## - the lock card: first lock Cancel · Lock from what is held (1 at the bottom), an edit Unlock · Save from the lock (0 at the
##   bottom), no `/ N`, beyond what is held; a save shows three dots and stills the rest; yes: saved() and it closes; no: the lock
##   saved back in the stepper and `Couldn't save`; Cancel, a scrim tap and Back close it, nothing sent; Back waits for a save out;
## - the counter's card: `5 locked`, Sell / Sell All on the unlocked part, all locked Unlock · the grey `All locked` (it only
##   shakes); a cell's lift asks for the lock card, its long_press (the release) does not; the cell's pill;
## - on the farm (the scene, a local save): long-pressing the Egg opens the card over the open bag, Lock saves it (`Egg ×5
##   locked`, the pill `5`, `Egg ×12 · 5 locked`); the hoe does not hold; Back closes the card, not the bag; a failed save says
##   `Couldn't save` and keeps the lock; Unlock clears it (`Egg unlocked`); in the cottage the same card saves; at Jasmine's
##   counter Sell All sells the unlocked 7, the card then says Unlock · All locked, and its Unlock unlocks at once.
##   godot --headless --path "$QA" --script res://tests/dynamic_farm/test_locks.gd
const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const LocalStore = preload("res://modules/dynamic_farm/parcel_farm_local_store.gd")
const Fixture = preload("res://tests/dynamic_farm/selection_fixtures.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
## Loaded at run time: the counter and the card use scripts that use autoloads (Avatar, Localization), which a preload here
## would compile before.
var LockCard: GDScript
var Counter: GDScript
const SCENE_PATH := "res://scenes/dynamic_farm/dynamic_farm.tscn"
const COTTAGE := "res://scenes/dynamic_farm/parcel_cottage.tscn"
## The saves' folder, one per process (user:// is shared by every checkout on a machine).
var DIR := "user://test_locks_%d" % OS.get_process_id()
var checks := 0
var failures := 0

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)

func _run() -> void:
	LockCard = load("res://scenes/dynamic_farm/lock_card.gd")
	Counter = load("res://scenes/dynamic_farm/parcel_counter.gd")
	DirAccess.make_dir_recursive_absolute(DIR)
	for f in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(f))
	_shared_cases()
	_normalize()
	await _slot()
	await _stepper()
	await _card()
	await _counter()
	await _on_the_farm()
	await _in_the_cottage()
	await _at_the_counter()
	for f in DirAccess.get_files_at(DIR): DirAccess.remove_absolute(DIR.path_join(f))
	DirAccess.remove_absolute(DIR)
	print("LOCKS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)

func _frames(n: int) -> void:
	for i in n: await process_frame

static func _ints(v: Variant) -> Variant:
	if v is float and v == floorf(v): return int(v)
	if v is Array: return v.map(func(x): return _ints(x))
	if v is Dictionary:
		var out := {}
		for k in v: out[k] = _ints(v[k])
		return out
	return v

# ---------------------------------------------------------------- the rules (shared with the server)

func _shared_cases() -> void:
	var rules := ParcelFarm.rules()
	_check(ParcelFarm.lock_max(rules) == 999, "rules: lock_max 999 (%d)" % ParcelFarm.lock_max(rules))
	var shared = JSON.parse_string(FileAccess.get_file_as_string("res://tests/dynamic_farm/fixtures/lock_cases.json"))
	_check(shared is Dictionary and shared.cases.size() >= 20, "lock cases: the shared fixture reads")
	for c: Dictionary in shared.cases:
		var farm := ParcelFarm.normalize(c.farm)
		var frozen := JSON.stringify(farm, "", true)
		var r := ParcelFarm.apply(rules, farm, c.commands, int(c.now))
		var got := {"ok": true, "bag": r.state.bag, "coins": r.state.coins, "locks": r.state.get("locks", {})} if r.ok \
			else {"ok": false, "index": r.index, "code": r.code, "detail": r.get("detail", {})}
		var want := JSON.stringify(_ints(c.expect), "", true)
		_check(JSON.stringify(_ints(got), "", true) == want, "lock case '%s': %s, server %s" % [c.name, JSON.stringify(_ints(got)), want])
		_check(JSON.stringify(farm, "", true) == frozen, "lock case '%s': the input save is untouched" % c.name)
	var bad := ParcelFarm.apply(rules, ParcelFarm.empty_state(), [{"type": "set_lock", "item": "egg", "count": -1}], 0)
	_check(not bad.ok and bad.code == "SCHEMA", "set_lock -1: SCHEMA")
	bad = ParcelFarm.apply(rules, ParcelFarm.empty_state(), [{"type": "set_lock", "item": "egg"}], 0)
	_check(not bad.ok and bad.code == "SCHEMA", "set_lock without a count: SCHEMA")

func _normalize() -> void:
	var raw := ParcelFarm.empty_state()
	raw.locks = {"egg": 5, "milk": 0, "wood": 1.5, "stone": -2, "wool": 100000, "crop_carrot": 24.0}
	var read := ParcelFarm.normalize(JSON.parse_string(JSON.stringify(raw)))
	_check(read.get("locks") == {"egg": 5, "crop_carrot": 24}, "normalize: the well-formed locks only (%s)" % [read.get("locks")])
	raw.locks = {"egg": 0}
	_check(not ParcelFarm.normalize(raw).has("locks"), "normalize: none well formed, no locks")
	_check(not ParcelFarm.normalize(ParcelFarm.empty_state()).has("locks"), "normalize: a save without locks has none")
	var farm := {"bag": {"egg": 12}, "locks": {"egg": 24}}
	_check(ParcelFarm.locked(farm, "egg") == 24 and ParcelFarm.unlocked(farm, "egg") == 0 and ParcelFarm.unlocked({"bag": {"egg": 12},
		"locks": {"egg": 5}}, "egg") == 7, "locked / unlocked: 24 locked of 12 leaves none, 5 of 12 leaves 7")
	var rules := ParcelFarm.rules()
	_check(ParcelFarm.lockable(rules, "egg") and ParcelFarm.lockable(rules, "wood") and ParcelFarm.lockable(rules, "fish_crucian")
		and not ParcelFarm.lockable(rules, "hoe_starter") and not ParcelFarm.lockable(rules, "seed_carrot")
		and not ParcelFarm.lockable(rules, "dish_carrot_cake") and not ParcelFarm.lockable(rules, "bait_worm"),
		"lockable: crops, eggs, wood, fish; not tools, seeds, dishes or bait")

# ---------------------------------------------------------------- the slot

func _mouse(pressed: bool, at: Vector2) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = at
	return e

func _motion(at: Vector2) -> InputEventMouseMotion:
	var e := InputEventMouseMotion.new()
	e.position = at
	return e

func _slot() -> void:
	var t := {"now": 1000}
	var slot := UiBagSlot.new({"id": "egg", "icon": null, "qty": 12})
	slot.clock = func() -> int: return int(t.now)
	slot.size = Vector2.ONE * 72
	slot.theme = UiKit.theme()   # as in the game (the default font stands taller)
	root.add_child(slot)
	await _frames(1)
	var taps := []
	var helds := []
	slot.tapped.connect(func(id: String): taps.append(id))
	slot.held.connect(func(id: String): helds.append(id))
	var mid := slot.size * 0.5
	# Not holdable: the tap as ever, and no hold however long.
	slot._gui_input(_mouse(true, mid))
	t.now += 900
	slot._process(0.0)
	slot._gui_input(_mouse(false, mid))
	_check(taps == ["egg"] and helds.is_empty(), "not holdable: a long press is still a tap (%s / %s)" % [taps, helds])
	slot.holdable = true
	taps.clear()
	# Held still 450 ms: held(), and the release is no tap.
	slot._gui_input(_mouse(true, mid))
	_check(slot.is_processing(), "held down: the slot ticks")
	t.now += 449
	slot._process(0.0)
	_check(helds.is_empty(), "449 ms: not yet")
	t.now += 1
	slot._process(0.0)
	_check(helds == ["egg"], "450 ms: held(egg) with the finger still down (%s)" % [helds])
	slot._gui_input(_mouse(false, mid))
	_check(taps.is_empty(), "the lift's release is no tap")
	# A quick release: the tap.
	helds.clear()
	slot._gui_input(_mouse(true, mid))
	t.now += 200
	slot._process(0.0)
	slot._gui_input(_mouse(false, mid))
	_check(taps == ["egg"] and helds.is_empty(), "quick: a tap, no hold")
	# Moving past the slop first: the scroll's, neither.
	taps.clear()
	slot._gui_input(_mouse(true, mid))
	slot._gui_input(_motion(mid + Vector2(0, 13)))
	t.now += 600
	slot._process(0.0)
	slot._gui_input(_mouse(false, mid + Vector2(0, 13)))
	_check(taps.is_empty() and helds.is_empty(), "moved 13 px first: no tap, no hold (%s / %s)" % [taps, helds])
	# A scroll taking the touch: neither.
	slot._gui_input(_mouse(true, mid))
	slot.notification(Control.NOTIFICATION_SCROLL_BEGIN)
	t.now += 600
	slot._process(0.0)
	slot._gui_input(_mouse(false, mid))
	_check(taps.is_empty() and helds.is_empty() and not slot.is_processing(), "the scroll took it: no tap, no hold")
	# The lock pill: the lock itself, at the disc's top left; 0 hides it.
	_check(slot.lock_text() == "", "no lock, no pill")
	slot.locked = 24
	await _frames(1)
	var pill: Control = slot.get_node("LockPill")
	_check(slot.lock_text() == "24" and pill.visible and pill.position == UiBagSlot.LOCK_PILL_AT and pill.size.y == 18.0,
		"the pill reads the lock (24 of 12), 18 high at the top left (%s, %s)" % [slot.lock_text(), pill.size])
	_check(slot.state != UiBagSlot.State.LOCKED, "a locked item is not the slot's LOCKED state")
	slot.locked = 0
	_check(slot.lock_text() == "" and not pill.visible, "unlocked: the pill goes")
	slot.queue_free()
	await _frames(1)

# ---------------------------------------------------------------- the stepper

func _stepper() -> void:
	var s := UiStepper.new(999)
	s.min_value = 0
	s.value = 5
	root.add_child(s)
	await _frames(1)
	s.value = -3
	_check(s.value == 0 and s.end_grey(-1) and not s.end_grey(1), "min 0: down to 0, its − grey")
	s.min_value = 1
	_check(s.value == 1, "min 1 lifts the value")
	s.hold_repeat = true
	s.value = 5
	s._hold_start(1)
	s._process(0.39)
	_check(s.value == 5, "held + under 0.4 s: no step yet")
	s._process(0.02)
	_check(s.value == 6, "held + past 0.4 s: one step (%d)" % s.value)
	s._process(0.95)
	_check(s.value > 12, "held on: it keeps stepping, faster (%d)" % s.value)
	var at := s.value
	s._hold_stop()
	s._pressed_end(1)
	_check(s.value == at and not s.holding(), "let go: the release does not step once more")
	s._pressed_end(1)
	_check(s.value == at + 1, "a tap after: one step")
	s.value = 997
	s._hold_start(1)
	s._process(3.0)
	_check(s.value == 999 and not s.holding(), "held to the top: it stops there (%d)" % s.value)
	var plain := UiStepper.new(99)
	plain._hold_start(1)
	plain._process(2.0)
	_check(plain.value == 1, "hold_repeat off (the counter rows): holding does nothing more")
	s.queue_free()
	plain.queue_free()
	await _frames(1)

# ---------------------------------------------------------------- the card

class Sender extends RefCounted:
	var sent: Array = []
	var answer := {"ok": true}
	var gate := false
	func send(c: Dictionary) -> Dictionary:
		sent.append(c)
		while gate: await Engine.get_main_loop().process_frame
		return answer

func _keys_of(card: Control) -> Array:
	return card.keys.map(func(k: UiCommandButton): return k.label)

func _card() -> void:
	var to := Sender.new()
	# First lock: Cancel · Lock from what is held (12), 1 at the bottom; no `/ 12`.
	var card: Control = LockCard.new("egg", "Egg", null, 12, 0, 999, to.send)
	root.add_child(card)
	await _frames(2)
	_check(_keys_of(card) == ["Cancel", "Lock"] and card.stepper.value == 12 and card.stepper.min_value == 1 and card.stepper.max_value == 999,
		"first lock: Cancel · Lock, from 12, 1–999 (%s, %d)" % [_keys_of(card), card.stepper.value])
	var texts := card.find_children("*", "Label", true, false).map(func(l: Label): return l.text)
	_check(not texts.any(func(x: String): return x.contains("/")) and texts.has("Egg") and not texts.has("Lock"),
		"no `/ N`, no `Lock` label, the name (%s)" % [texts])
	_check(card.card.custom_minimum_size.x == LockCard.CARD_W and not card.error_label.visible, "320 wide, no error")
	card.stepper.value = 24
	_check(card.stepper.value == 24, "the lock may pass what is held (24 of 12)")
	# Lock: three dots on it, Cancel and the stepper still; the answer closes it.
	to.gate = true
	var saved := []
	card.saved.connect(func(i: String, n: int): saved.append([i, n]))
	card.keys[1].activated.emit()
	await _frames(1)
	_check(to.sent == [{"type": "set_lock", "item": "egg", "count": 24}], "Lock sends set_lock egg 24 (%s)" % [to.sent])
	_check(card.holding(1) and card.keys[1].label == "" and card.keys[0].is_busy() and card.stepper.process_mode == Node.PROCESS_MODE_DISABLED,
		"saving: Lock's three dots, Cancel and the stepper still")
	card.cancel()
	card.scrim.gui_input.emit(_mouse(true, Vector2(5, 5)))
	_check(not card.is_closing(), "saving: Cancel and a scrim tap wait for the answer")
	card.keys[1].activated.emit()
	_check(to.sent.size() == 1, "saving: another tap sends nothing more")
	to.gate = false
	await _frames(3)
	_check(saved == [["egg", 24]] and card.is_closing(), "answered: saved(egg, 24), the card closes")
	await create_timer(0.6).timeout
	_check(not is_instance_valid(card), "gone after its exit")
	# An edit: Unlock · Save from the lock, 0 at the bottom; a refusal goes back to the lock saved.
	to.sent.clear()
	to.answer = {"ok": false, "code": "NETWORK"}
	card = LockCard.new("egg", "Egg", null, 12, 5, 999, to.send)
	root.add_child(card)
	await _frames(2)
	_check(_keys_of(card) == ["Unlock", "Save"] and card.stepper.value == 5 and card.stepper.min_value == 0, "edit: Unlock · Save from 5, 0 at the bottom")
	card.stepper.value = 3
	card.keys[1].activated.emit()
	await _frames(3)
	_check(to.sent == [{"type": "set_lock", "item": "egg", "count": 3}] and card.stepper.value == 5 and card.error_label.visible
		and card.error_label.text == "Couldn't save" and not card.is_closing() and not card.holding(1) and not card.keys[0].is_busy(),
		"refused: back to 5, `Couldn't save`, the keys live (%d)" % card.stepper.value)
	# Retry: step again, Save, it takes.
	to.answer = {"ok": true}
	card.stepper.value = 3
	card.keys[1].activated.emit()
	await _frames(3)
	_check(card.is_closing() and not card.error_label.visible, "retried: saved, closing")
	await _frames(20)
	# Unlock: one tap saves 0.
	to.sent.clear()
	card = LockCard.new("egg", "Egg", null, 12, 5, 999, to.send)
	root.add_child(card)
	await _frames(2)
	card.keys[0].activated.emit()
	await _frames(3)
	_check(to.sent == [{"type": "set_lock", "item": "egg", "count": 0}] and card.is_closing(), "Unlock: 0 sent at once, closing")
	await _frames(20)
	# Cancel, a scrim tap, Back: closed, nothing sent.
	to.sent.clear()
	for how in ["cancel", "scrim", "back"]:
		card = LockCard.new("egg", "Egg", null, 12, 0, 999, to.send)
		root.add_child(card)
		await _frames(2)
		card.stepper.value = 3
		match how:
			"cancel": card.keys[0].activated.emit()
			"scrim": card.scrim.gui_input.emit(_mouse(true, Vector2(5, 5)))
			"back": _check(card.back(), "Back is taken by the card")
		_check(card.is_closing(), "%s: closing" % how)
		await _frames(20)
	_check(to.sent.is_empty(), "Cancel / scrim / Back: nothing sent")

# ---------------------------------------------------------------- the counter card

func _counter_farm(bag: Dictionary, locks: Dictionary) -> Dictionary:
	var farm := ParcelFarm.empty_state()
	farm.bag = bag
	farm.coins = 640
	if not locks.is_empty(): farm.locks = locks
	return farm

func _labels(spec: Dictionary) -> Array:
	return spec.buttons.map(func(b: Dictionary): return [b.label, str(b.kind)])

func _counter() -> void:
	var prices: Dictionary = ParcelFarm.rules().economy.sell_prices
	var counter: Control = Counter.new(_counter_farm({"egg": 12, "milk": 3}, {}), prices, {"name": "Jasmine", "role": "Market", "title": "Jasmine's Market"}, null)
	root.add_child(counter)
	await _frames(2)
	var s: Dictionary = counter.spec("egg")
	_check(s.facts == ["20 each"] and _labels(s) == [["Sell", "secondary"], ["Sell All · 240 coins", "primary"]], "no lock: as before (%s)" % [_labels(s)])
	counter.refresh(_counter_farm({"egg": 12, "milk": 3}, {"egg": 5}))
	s = counter.spec("egg")
	_check(s.facts == ["20 each", "5 locked"] and _labels(s) == [["Sell", "secondary"], ["Sell All · 140 coins", "primary"]]
		and s.buttons[1].payload.count == 7 and s.buttons[0].payload.count == 1, "5 of 12 locked: `5 locked`, Sell All the 7 (%s)" % [_labels(s)])
	_check(counter.grid.cell_for("egg").lock_text() == "5" and counter.grid.cell_for("milk").lock_text() == "", "the egg's cell has the pill 5, the milk none")
	counter.refresh(_counter_farm({"egg": 12}, {"egg": 24}))
	s = counter.spec("egg")
	_check(s.facts == ["20 each", "24 locked"] and _labels(s) == [["Unlock", "secondary"], ["All locked", "unavailable"]],
		"24 locked of 12: `24 locked`, Unlock · All locked (%s)" % [_labels(s)])
	_check(counter.grid.cell_for("egg").lock_text() == "24", "the pill reads the lock itself (24)")
	# The card's keys: Unlock asks the town; the grey All locked sends nothing.
	var asked := {"lock": [], "unlock": [], "sell": []}
	counter.lock_requested.connect(func(id: String): asked.lock.append(id))
	counter.unlock_requested.connect(func(id: String): asked.unlock.append(id))
	counter.sell_requested.connect(func(id: String, n: int): asked.sell.append([id, n]))
	counter.select("egg")
	await _frames(2)
	counter.sheet.action_requested.emit(&"unlock", "egg", {})
	counter.sheet.unavailable_requested.emit(&"sell_all", "egg", "All locked")
	_check(asked.unlock == ["egg"] and asked.sell.is_empty(), "Unlock asks the town; All locked sends nothing (%s)" % [asked])
	# A cell's lift (held 450 ms, finger down) asks for the lock card; the release's long_press does not ask again.
	counter.grid.cell_gesture.emit({"id": "egg"}, {"kind": &"lift", "pos": Vector2.ZERO})
	counter.grid.cell_gesture.emit({"id": "egg"}, {"kind": &"long_press", "pos": Vector2.ZERO})
	_check(asked.lock == ["egg"], "lift: lock_requested once (%s)" % [asked.lock])
	counter.queue_free()
	await _frames(2)
	# A counter built with a lock before it is in the tree: the pill is its own 18 high, not stretched over the cell.
	counter = Counter.new(_counter_farm({"egg": 12}, {"egg": 5}), prices, {"name": "Jasmine", "role": "Market", "title": "Jasmine's Market"}, null)
	counter.theme = UiKit.theme()   # as in the game
	root.add_child(counter)
	await _frames(4)
	var pill: Control = counter.grid.cell_for("egg").get_node("LockPill")
	_check(pill.size.y == 18.0 and pill.size.x < 40.0 and pill.position == Vector2(-4, -4), "first draw: the pill 18 high at the top left (%s)" % [pill.size])
	counter.queue_free()
	await _frames(2)

# ---------------------------------------------------------------- on the farm

class Router extends Node:
	var stack: Array = []
	func top_instance() -> Node: return stack.back() if not stack.is_empty() else null
	func pop_instance() -> void: pass

## Fails every send while `refuse` is up (a lost connection), else the local store's.
class FlakyStore extends RefCounted:
	var store: RefCounted
	var refuse := false
	func _init(s: RefCounted) -> void: store = s
	func enter() -> Dictionary: return store.enter()
	func read() -> Dictionary: return store.read()
	func send(version: int, commands: Array) -> Dictionary:
		if refuse: return {"ok": false, "code": "NETWORK"}
		return store.send(version, commands)

## Holds the slot down for its long press (a fake clock), then lets go.
func _hold(slot: UiBagSlot) -> void:
	var t := {"now": 50000}
	slot.clock = func() -> int: return int(t.now)
	var mid := slot.size * 0.5
	slot._gui_input(_mouse(true, mid))
	t.now += 450
	slot._process(0.0)
	slot._gui_input(_mouse(false, mid))
	await _frames(3)

func _on_the_farm() -> void:
	RouterFixture.install(root, Router.new())
	var raw := Fixture.farm()
	var local := LocalStore.new(raw.block_id, DIR)
	var now := int(Time.get_unix_time_from_system() * 1000.0)
	var seeded := ParcelFarm.empty_state()
	seeded.welcomed_at = now - 86400000
	seeded.bag = {"blueprint_cottage": 1}
	seeded = ParcelFarm.apply(ParcelFarm.rules(), seeded, [{"type": "place_house", "x": 9, "y": 9}], now).state
	seeded.bag = {"hoe_starter": 1, "egg": 12, "crop_carrot": 9, "seed_carrot": 3}
	seeded.energy = {"value": 60, "at": now, "rested_on": null}
	local._save(seeded, 3)
	var store := FlakyStore.new(local)
	var scene: Node = (load(SCENE_PATH) as PackedScene).instantiate()
	scene.setup({"farm": raw, "dataset": raw.dataset_version, "block_id": raw.block_id, "own_parcel": true, "farm_store": store})
	var state := {"ready": false}
	scene.preview_ready.connect(func(_summary): state.ready = true)
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 60000
	while not state.ready and Time.get_ticks_msec() < deadline: await process_frame
	var farming: Node = scene.get_node("ParcelFarming")
	deadline = Time.get_ticks_msec() + 20000
	while not farming.loaded() and Time.get_ticks_msec() < deadline: await process_frame
	await _frames(10)
	farming.bag_seen_path = DIR.path_join("bag_seen.json")
	farming.blueprints_seen_path = DIR.path_join("blueprints_seen.json")
	farming._bar.bag_requested.emit()
	await create_timer(0.5).timeout
	_check(farming.bag_open(), "the bag opens")
	var egg: UiBagSlot = farming._bag_slots.get("egg")
	var hoe: UiBagSlot = farming._bag_slots.get("hoe_starter")
	_check(egg != null and egg.holdable and hoe != null and not hoe.holdable and not farming._bag_slots.seed_carrot.holdable,
		"the egg holds; the hoe and the seeds do not")
	await _hold(hoe)
	_check(farming.lock_card == null and farming.bag_selected == "hoe_starter", "the hoe held: no card, its release the tap as ever")
	farming.select_bag_item("")
	await _hold(egg)
	var card: Control = farming.lock_card
	_check(card != null and card.is_inside_tree() and farming.bag_open() and card.stepper.value == 12 and _keys_of(card) == ["Cancel", "Lock"],
		"the egg held: the card over the open bag, Cancel · Lock from 12")
	_check(farming.bag_selected == "", "the hold is no tap: nothing picked")
	_check(scene.close_modal() and farming.lock_card == null and farming.bag_open(), "Back: the card closes, the bag stays")
	await _frames(20)
	await _hold(egg)
	card = farming.lock_card
	card.stepper.value = 5
	card.keys[1].activated.emit()
	await create_timer(0.4).timeout
	_check(local.read().farm.get("locks", {}) == {"egg": 5}, "Lock: saved (%s)" % [local.read().farm.get("locks")])
	_check(farming.lock_card == null and farming._toast.current_text() == "Egg ×5 locked", "closed; `Egg ×5 locked` (%s)" % farming._toast.current_text())
	egg = farming._bag_slots.get("egg")
	_check(egg.lock_text() == "5", "the egg's pill: 5 (%s)" % egg.lock_text())
	farming.select_bag_item("egg")
	_check(farming._picked_name.text == "Egg ×12 · 5 locked", "the name line: `Egg ×12 · 5 locked` (%s)" % farming._picked_name.text)
	farming.select_bag_item("")
	# A failed save: `Couldn't save`, the lock as it was.
	store.refuse = true
	await _hold(egg)
	card = farming.lock_card
	_check(_keys_of(card) == ["Unlock", "Save"] and card.stepper.value == 5, "held again: Unlock · Save from 5")
	card.stepper.value = 3
	card.keys[1].activated.emit()
	await create_timer(0.3).timeout
	_check(farming.lock_card == card and card.error_label.visible and card.stepper.value == 5 and local.read().farm.locks == {"egg": 5},
		"refused: `Couldn't save`, back to 5, the save as it was")
	store.refuse = false
	card.keys[0].activated.emit()
	await create_timer(0.4).timeout
	_check(not local.read().farm.has("locks") and farming._toast.current_text() == "Egg unlocked", "Unlock: no locks, `Egg unlocked`")
	_check(farming._bag_slots.egg.lock_text() == "", "the pill gone")
	# Locked items still go to other uses: the farm's own sell refusal is the server's job; closing the bag closes the card.
	await _hold(farming._bag_slots.egg)
	_check(farming.lock_card != null, "held: the card")
	farming.close_bag()
	_check(farming.lock_card == null and not farming.bag_open(), "the bag closing takes the card with it, nothing saved")
	_check(not local.read().farm.has("locks"), "still nothing locked")
	scene.queue_free()
	await _frames(6)

func _in_the_cottage() -> void:
	var router := Router.new()
	RouterFixture.install(root, router)
	var store := LocalStore.new("p-locks", DIR)
	var t0 := int(Time.get_unix_time_from_system() * 1000.0)
	var farm := ParcelFarm.empty_state()
	farm.welcomed_at = t0
	farm.bag = {"blueprint_cottage": 1}
	farm = ParcelFarm.apply(ParcelFarm.rules(), farm, [{"type": "place_house", "x": 9, "y": 9}], t0).state
	farm.bag = {"crop_carrot": 4, "hoe_starter": 1}
	farm.locks = {"crop_carrot": 2}
	farm.energy = {"value": 120, "at": t0, "rested_on": null}
	store._save(farm, 5)
	var room: Node3D = (load(COTTAGE) as PackedScene).instantiate()
	room.setup({"store": store, "parcel_id": "p-locks", "farm": farm, "farm_version": 5, "clock_offset": 0})
	room.bag_seen_path = DIR.path_join("cottage_seen.json")
	router.stack.append(room)
	root.add_child(room)
	await _frames(6)
	room._bar.bag_requested.emit()
	await _frames(10)
	var carrot: UiBagSlot = room._bag_slots.get("crop_carrot")
	_check(carrot != null and carrot.holdable and carrot.lock_text() == "2" and not room._bag_slots.hoe_starter.holdable,
		"cottage: the carrot's pill 2, it holds; the hoe does not")
	room.pick_bag_item("crop_carrot")
	_check(room._bag_line.text == "Carrot ×4 · 2 locked", "cottage name line (%s)" % room._bag_line.text)
	room.pick_bag_item("")
	await _hold(carrot)
	var card: Control = room.lock_card
	_check(card != null and _keys_of(card) == ["Unlock", "Save"] and card.stepper.value == 2, "cottage: the card from 2")
	card.stepper.value = 4
	card.keys[1].activated.emit()
	await create_timer(0.4).timeout
	_check(store.read().farm.get("locks") == {"crop_carrot": 4} and room._bag_slots.crop_carrot.lock_text() == "4",
		"cottage: Save → 4 saved, the pill 4")
	await _hold(room._bag_slots.crop_carrot)
	_check(room.is_back_navigation_locked() and room.lock_card == null and room.bag_open(), "cottage Back: the card, not the bag")
	room.close_bag()
	room.queue_free()
	await _frames(6)

func _at_the_counter() -> void:
	const PARCEL := "p-locks-town"
	var Town: GDScript = load("res://scenes/dynamic_farm/parcel_town.gd")
	var store := LocalStore.new(PARCEL, DIR)
	var t0 := int(Time.get_unix_time_from_system() * 1000.0)
	store._save(ParcelFarm.normalize({"v": 1, "buildings": [], "house": null, "cleared": [], "tilled": [], "crops": {},
		"bag": {"egg": 12, "milk": 3}, "welcomed_at": t0 - 86400000, "coins": 640, "sales": 3, "gathered": {}, "blueprints_claimed": {},
		"energy": {"value": 200, "at": t0, "rested_on": null}, "drops": [], "drop_seq": 0, "level": 3, "requests_done": 0,
		"locks": {"egg": 5}}), 1)
	var town: Control = Town.open(root, Town.MARKET, store, PARCEL, DIR.path_join("met.json"))
	town.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	await _frames(30)
	town.open_counter()
	await _frames(30)
	var counter: Control = town.counter
	_check(counter != null and counter.grid.cell_for("egg").lock_text() == "5", "counter: the egg's pill 5")
	counter.select("egg")
	await _frames(4)
	var s: Dictionary = counter.spec("egg")
	await town.sell("egg", int(s.buttons[1].payload.count))
	await _frames(4)
	var saved: Dictionary = store.read().farm
	_check(saved.bag.get("egg") == 5 and int(saved.coins) == 640 + 7 * 20 and saved.locks == {"egg": 5}, "Sell All: the 7 unlocked sold, 5 kept, locked")
	s = counter.spec("egg")
	_check(_labels(s) == [["Unlock", "secondary"], ["All locked", "unavailable"]] and counter.sheet.is_open(), "then: Unlock · All locked, the card open")
	var refused: Dictionary = await town.sell("egg", 1)
	_check(not refused.get("ok", true) and refused.get("code") == "LOCKED", "a sale past it is refused LOCKED (the store too)")
	# The cell held: the lock card over the counter; Back closes it, the counter stays.
	counter.grid.cell_gesture.emit({"id": "egg"}, {"kind": &"lift", "pos": Vector2.ZERO})
	await _frames(3)
	_check(town.lock_card != null and town.lock_card.get_parent() == counter and _keys_of(town.lock_card) == ["Unlock", "Save"],
		"counter lift: the card over the panel, Unlock · Save")
	_check(town.step_back() and town.lock_card == null and is_instance_valid(counter) and town.counter == counter, "Back: the card closes, the counter stays")
	await _frames(20)
	# The card's Unlock: at once, Sell · Sell All again.
	await town.unlock("egg")
	await _frames(4)
	_check(not store.read().farm.has("locks") and town.toast.current_text() == "Egg unlocked", "Unlock: unlocked, `Egg unlocked`")
	_check(_labels(counter.spec("egg")) == [["Sell", "secondary"], ["Sell All · 100 coins", "primary"]] and counter.grid.cell_for("egg").lock_text() == "",
		"Sell · Sell All · 100 coins again, no pill")
	town.close()
	await _frames(6)
