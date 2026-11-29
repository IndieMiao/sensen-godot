extends Control
## The warming cabinet's sheet in the cottage (SEN-C-225, 0.4.7; C-220 design note §4, P0's COOK-P0-6 rebuilt for the
## parcel's save, the P0 sheet untouched): × over a drawer with `Warming Cabinet 2/6`, the dishes it keeps as rows
## (icon, name, quality, `+N Energy`, `×n`; tapping one selects it) and, under the selected row, `Eat · +N Energy` (the
## bag's Eat states, ParcelMeals) and `Take one` (into the bag). `No dishes yet` when it is empty. It only reports
## (`command`); the cottage sends and refreshes it from the answer. Copy as PM finalised it on SEN-C-225#11 (C-45).

signal command(cmd: Dictionary)
signal close_requested

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const Meals = preload("res://modules/dynamic_farm/parcel_meals.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")
const HEIGHT := 369.0          # COOK-P0-6's sheet
const CLOSE_GAP := 6.0         # × 44 sits 6 above the sheet's top edge
const _INSET := 4.0
const _SELECTED_RADIUS := 12.0

var rules := {}
var farm := {}
var now_ms := Callable()
var selected := ""
var safe_bottom := 0.0
## The selected row's keys (tests read them).
var eat_key: UiCommandButton
var take_key: UiCommandButton

var _drawer: UiDrawer
var _close: UiCloseButton
var _list: VBoxContainer
var _rows := {}

## `now`: the server's clock now (ms), for the day's meals.
func _init(rules_: Dictionary, farm_: Dictionary, now: Callable) -> void:
	rules = rules_
	farm = farm_
	now_ms = now
	name = "CabinetSheet"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	theme = UiKit.theme()

func _ready() -> void:
	_drawer = UiDrawer.new(HEIGHT)
	_drawer.safe_bottom = safe_bottom
	_drawer.close_requested.connect(func(): close_requested.emit())
	add_child(_drawer)
	var inset := MarginContainer.new()
	for side in [&"margin_left", &"margin_top", &"margin_right"]: inset.add_theme_constant_override(side, int(_INSET))
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_drawer.body.add_child(inset)
	var scroll := TouchScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inset.add_child(scroll)
	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", int(UiTokens.SPACE_OVERLAY_BODY))
	scroll.add_child(_list)
	_close = UiCloseButton.new()
	_close.name = "Close"
	_close.pressed.connect(func(): close_requested.emit())
	add_child(_close)
	resized.connect(_place_close)
	refresh(farm)

func _place_close() -> void:
	_close.position = Vector2(size.x - UiTokens.SPACE_PAGE - UiTokens.SIZE_CLOSE, size.y - HEIGHT - safe_bottom - CLOSE_GAP - UiTokens.SIZE_CLOSE)

## What the sheet shows (pure; tests read it): {title, rows: [{id, title, state, effect, quantity}]}, rows in the save's order.
static func model(rules_: Dictionary, farm_: Dictionary, now: int) -> Dictionary:
	var k: Dictionary = rules_.get("kitchen", {})
	var day := ParcelFarm.day_key(rules_, now)
	var rows: Array = []
	var cabinet: Dictionary = Kitchen.kitchen(farm_).get("cabinet", {})
	for id: String in cabinet:
		var dish := Kitchen.parse_dish(id)
		if dish.is_empty() or int(cabinet[id]) <= 0: continue
		rows.append({"id": id, "title": KitchenCopy.dish_name(str(dish.recipe)), "state": KitchenCopy.QUALITY[int(dish.quality)],
			"effect": "+%d Energy" % Kitchen.meal_value(k, farm_, id, day), "quantity": "×%d" % int(cabinet[id])})
	return {"title": KitchenCopy.CABINET_TITLE % [Kitchen.cabinet_count(farm_), Kitchen.cabinet_cap(k, farm_)], "rows": rows}

func refresh(farm_: Dictionary) -> void:
	farm = farm_
	if _list == null: return
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_rows = {}
	eat_key = null
	take_key = null
	var now: int = now_ms.call() if now_ms.is_valid() else int(Time.get_unix_time_from_system() * 1000.0)
	var m := model(rules, farm, now)
	var header := UiObjectHeader.new({title = str(m.title)})
	header.name = "Header"
	_list.add_child(header)
	var rows: Array = m.rows
	if rows.is_empty():
		var empty := UiEmptyState.new(KitchenCopy.CABINET_EMPTY, P0Logic.icon("dish_mystery"), "", UiEmptyState.Kind.ROW)
		empty.name = "Empty"
		_list.add_child(empty)
		_place_close.call_deferred()
		return
	if selected == "" or not rows.any(func(r): return r.id == selected): selected = str(rows[0].id)
	for r: Dictionary in rows:
		_list.add_child(_row(r))
		if str(r.id) == selected: _list.add_child(_actions(str(r.id), now))
	_place_close.call_deferred()

## A row is a button: tapping it selects the dish (selected = primary tint with a primary edge, COOK-P0-6).
func _row(r: Dictionary) -> Control:
	var b := Button.new()
	b.name = "Row_" + str(r.id).replace("@", "_")
	b.focus_mode = Control.FOCUS_NONE
	var on := str(r.id) == selected
	var box := UiStyleBox.make(UiTokens.COLOR_PRIMARY_TINT if on else UiTokens.COLOR_SURFACE, _SELECTED_RADIUS,
		UiTokens.COLOR_PRIMARY if on else UiTokens.COLOR_BORDER, UiTokens.STROKE_DEFAULT)
	for st in [&"normal", &"hover", &"pressed", &"focus", &"hover_pressed"]: b.add_theme_stylebox_override(st, box)
	var row := UiItemRow.new({icon = KitchenCopy.item_icon(str(r.id)), title = str(r.title), state = str(r.state),
		effect = str(r.effect), quantity = str(r.quantity)})
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.add_theme_constant_override(&"margin_left", int(UiTokens.SPACE_ROW))
	row.add_theme_constant_override(&"margin_right", int(UiTokens.SPACE_ROW))
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(row)
	b.custom_minimum_size.y = row.get_combined_minimum_size().y
	row.minimum_size_changed.connect(func(): b.custom_minimum_size.y = row.get_combined_minimum_size().y)
	var id := str(r.id)
	_rows[id] = b
	b.pressed.connect(func():
		selected = id
		refresh(farm))
	return b

## The selected row's keys: Eat (the bag's states, from the cabinet) and Take one.
func _actions(id: String, now: int) -> Control:
	var box := VBoxContainer.new()
	box.name = "Actions"
	box.add_theme_constant_override(&"separation", int(UiTokens.SPACE_OVERLAY_BODY))
	var eat := Meals.eat_state(rules, farm, id, now, true)
	eat_key = UiCommandButton.new(str(eat.get("text", "Eat")))
	eat_key.name = "Eat"
	eat_key.reason = str(eat.get("reason", ""))
	eat_key.sends = true
	eat_key.activated.connect(func(): command.emit(eat.command))
	box.add_child(eat_key)
	take_key = UiCommandButton.new(KitchenCopy.TAKE_ONE, UiCommandButton.Kind.SECONDARY)
	take_key.name = "Take"
	take_key.sends = true
	take_key.activated.connect(func(): command.emit({"type": "cabinet_take", "item": id}))
	box.add_child(take_key)
	return box
