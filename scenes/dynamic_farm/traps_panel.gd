extends "res://scenes/dynamic_farm/shop_panel.gd"
## SEN-C-777 (R20, R37): the pier's fish traps' panel (pier_traps.gd opens it), the shop panels' 336-wide modal: `Fish Traps` on its
## tag, a HAND-IN row per trap owned — `Fish Trap 1`, its state (`Empty`, `5h 12m left`, `Ready · 3 fish`) and its key: `Set` with
## a Pea Bait as its NEED-TILE (grey without one), `Collect` once ready (grey until then). The keys report `command_requested`; the
## pier sends the command and redraws the panel from the answer. Copy: ProcessingCopy (PM finalises per C-45).
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const Processing = preload("res://modules/dynamic_farm/parcel_processing.gd")
const Copy = preload("res://modules/dynamic_farm/processing_copy.gd")
const PierTraps = preload("res://scenes/dynamic_farm/pier_traps.gd")
signal command_requested(command: Dictionary)
const ICON := 40.0
var rules := {}
var farm := {}
var now_ms: Callable
var keys := {}
var _list: VBoxContainer
var _tick := 0.0
## The rows drawn last (the tick redraws only when they change, so a key under a finger stays).
var _shown: Array = []

func _init(rules_: Dictionary, farm_: Dictionary, now_ms_: Callable) -> void:
	super(Copy.TRAPS, UiArt.hero("parcel"))
	name = "TrapsPanel"
	rules = rules_
	now_ms = now_ms_
	_list = VBoxContainer.new()
	_list.name = "Cards"
	_list.add_theme_constant_override(&"separation", 10)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scrolling(_list)
	refresh(farm_)

## What the panel shows (pure; tests read it): a row per trap owned, {name, state, label, reason, command, tiles}.
static func model(rules_: Dictionary, farm_: Dictionary, now: int) -> Array:
	var t: Dictionary = rules_.get("processing", {}).get("traps", {})
	var out: Array = []
	var bait := int(farm_.get("bag", {}).get(t.get("bait", ""), 0))
	for i in PierTraps.owned(rules_, farm_):
		var slot := Processing.trap_slot(rules_, farm_, i)
		var row := {"trap": i, "name": Copy.TRAP_N % (i + 1), "tiles": [], "command": null, "reason": "", "label": Copy.SET}
		if slot.is_empty():
			row.state = Copy.TRAP_EMPTY
			row.tiles = [{"id": str(t.bait), "name": ParcelItems.name_of(str(t.bait)), "have": bait, "need": 1}]
			if bait > 0: row.command = {"type": "set_trap", "trap": i}
			else: row.reason = Copy.SET
		elif now < int(slot.ready_at):
			row.state = Copy.LEFT % P0Logic.span(float(int(slot.ready_at) - now))
			row.label = Copy.COLLECT
			row.reason = Copy.COLLECT
		else:
			row.state = Copy.TRAP_READY % (slot.fish as Array).size()
			row.label = Copy.COLLECT
			row.command = {"type": "collect_trap", "trap": i}
		out.append(row)
	return out

func refresh(farm_: Dictionary) -> void:
	farm = farm_
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	keys = {}
	_shown = model(rules, farm, int(now_ms.call()))
	for row: Dictionary in _shown: _list.add_child(_card(row))

func _process(dt: float) -> void:
	_tick += dt
	if _tick < 1.0 or closing: return
	_tick = 0.0
	if model(rules, farm, int(now_ms.call())) != _shown: refresh(farm)

func _card(row: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.name = "Card_%d" % int(row.trap)
	var box := UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, 16.0, UiTokens.COLOR_BORDER, UiTokens.STROKE_DEFAULT)
	card.add_theme_stylebox_override(&"panel", box.with_margins(10, 10, 10, 10))
	var hand := UiHandInRow.new()
	card.add_child(hand)
	# SEN-C-852: the fish trap's own item art (SEN-C-832) where it is in the build, else P0's trap (ParcelItems ICONS).
	var pic := UiKit.icon(ParcelItems.icon_of("fish_trap"), ICON)
	pic.name = "Icon"
	hand.set_picture(pic)
	var title := UiKit.label(str(row.name), UiTokens.STYLE_ROW_TITLE_XB15)
	title.name = "Name"
	hand.lines.add_child(title)
	var state := UiKit.label(str(row.state), UiTokens.STYLE_C12_B, UiTokens.COLOR_SECONDARY)
	state.name = "State"
	hand.lines.add_child(state)
	var tiles: Array = []
	for t: Dictionary in row.tiles:
		var tile := UiNeedTile.new(str(t.name), int(t.have), int(t.need), UiNeedTile.Size.S, ParcelItems.icon_of(str(t.id)))
		tile.name = "Need_%s" % t.id
		tiles.append(tile)
	hand.set_tiles(tiles)
	var key := UiCommandButton.new(str(row.label), UiCommandButton.Kind.PRIMARY, true)
	key.name = "Key"
	key.sends = true
	key.reason = str(row.reason)
	var c = row.command
	key.activated.connect(func(): if c != null: command_requested.emit(c))
	key.unavailable_pressed.connect(func(_r: String): UiHandInRow.refuse(key, tiles))
	hand.set_key(key)
	keys[int(row.trap)] = key
	return card
