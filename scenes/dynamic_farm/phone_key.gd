extends Control
## SEN-C-598 (the owner on SEN-C-591: "手机icon快捷入口应当在map和其他3D空间也常驻"; design SEN-C-597 D-1630, accepted
## with its locked-component reconsideration in SEN-Q-964): the farm's phone button away from the farm — on the map, the
## pier, Washington Square, another player's farm and the cottage with its kitchen (the pizzeria has none: the owner's
## answer on SEN-C-591#4 left it out). The same control as the
## farm's PhoneButton (ParcelFarming: the Ø36 glass in a 44 hit area, the white phone, `badge/notify`) in the same place:
## the glass 12 from the right edge, the hit area FARM_BOTTOM over the safe bottom (the farm's height over its action key).
## Where a control at the right reaches higher (the map's side keys under a raised card, the kitchen's drawer: the host's
## `yield_top`) the glass stands YIELD_GAP over it, and goes back to the farm's height once it is gone (D-1630 §1.4).
## A tap opens the same phone (ParcelPhone: Tasks / Inbox / Collection), placed as the farm's (C-L5), on the player's own
## save as last read (show_save): the same rows, and the same dot from the same record (PhoneSeen), so a task seen in one
## place is seen in all. Tapping the current row closes the phone and shows that step's tip again, a pill under the top
## bar (place_tip); nothing takes the player back to the farm (SEN-C-591#3, question 4). It is one of its host's HUD
## controls: the host's panels cover it, its full-screen pages and its hidden HUD take it away; with no save it is not shown.

## ParcelPhone, loaded when the phone first opens: it reads P0's content (P0Inbox), whose scripts need the autoloads, and
## the map's script is preloaded before them (tests, the app's first scene).
const PHONE := "res://scenes/dynamic_farm/parcel_phone.gd"
const TASKS_TAB := 0
const Tasks = preload("res://modules/dynamic_farm/parcel_tasks.gd")
const Guide = preload("res://modules/dynamic_farm/parcel_guide.gd")
const PhoneSeen = preload("res://modules/dynamic_farm/parcel_phone_seen.gd")
## The setup key under which the map hands a space it opens the player's own save (save_arg()).
const ARG := "phone_save"
## The hit area's bottom over the safe bottom: the farm's (ParcelFarming._place_bar: the quick bar 24 + 68, the clay key
## 10 over it, its group 152, PHONE_BUTTON_GAP 8, less the glass's 4 inset in the hit area).
const FARM_BOTTOM := 258.0
## The glass's bottom over the top of a control at the right that reaches higher (D-1630 §1.4).
const YIELD_GAP := UiTokens.SPACE_S4
## The open phone's right edge in from the screen's and its bottom over the glass (ParcelFarming, C-L5).
const PHONE_RIGHT := 14.0
const PHONE_ABOVE_BUTTON := UiTokens.SPACE_S4
## The dot follows the save's clock this often (a step the farm counts by time, as a crop's Harvest).
const REFRESH_S := 1.0
## The glass's inset in its hit area.
const INSET := (UiTokens.SIZE_TOUCH_MIN - UiTokens.SIZE_HUD_SIDE_BUTTON) * 0.5
## The column the hit area takes at the screen's right (52): what the pier's reel gauge keeps clear of (D-1630 §3).
const COLUMN_W := UiTokens.SIZE_SCREEN_EDGE - INSET + UiTokens.SIZE_TOUCH_MIN
## The tip while the guide has no line for the step (Build Cottage before the first visit to the farm, which hands out the
## blueprint; V-2206): the map's own line for it (DynamicFarmMap.PICK_HOME).
const HOME_TIP := "Tap your green parcel, then Enter my farm."

var button: UiGlassButton
## The open phone (ParcelPhone), null when closed; one closing plays out on its own.
var phone: Control
## The player's own parcel, its save as last read ({}: none, the button hidden) and the server's clock less this device's.
var block_id := ""
var farm := {}
var clock_offset_ms := 0
## The task last seen and the rows last counted done (PhoneSeen), as the farm keeps them.
var seen_task := ""
var tasks_reached := 0
## Where a new key keeps that record (tests point it elsewhere before a scene builds its key).
static var record_path := PhoneSeen.PATH
var seen_path := record_path
## The host's control at the right the button stays over: () -> the top edge of what it draws (this control's space),
## INF with none showing.
var yield_top := Callable()
## The map: the tip names the map's line for the step when it has one (ParcelGuide.map_text), as the map's own hint does.
var map_tips := false
## The tip while the guide has no line for the step (HOME_TIP; "" on the farm's own ground, as the farm's card).
var home_tip := HOME_TIP
## Tests: the safe bottom (UI units) in place of the device's.
var safe_bottom := -1.0
var _tip: ToastLayer
var _refresh_left := REFRESH_S
var _phone_at := Vector2.INF
## The key's index among its host's controls while the open phone holds it at the front (_raise), -1 otherwise.
var _home_index := -1

func _init() -> void:
	name = "PhoneKey"
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	button = UiGlassButton.new(UiArt.sys("phone"))
	button.name = "PhoneButton"
	button.visible = false
	button.size = Vector2.ONE * UiTokens.SIZE_TOUCH_MIN
	button.pressed.connect(func(): open_phone())
	add_child(button)
	_tip = ToastLayer.new()
	_tip.name = "PhoneTip"
	add_child(_tip)
	_tip.anchor_pill(UiTokens.SIZE_SCREEN_SAFE_INSET + UiTokens.SIZE_TOUCH_MIN + UiTokens.SPACE_S5)
	visibility_changed.connect(func(): if not visible: close_phone())

func _process(dt: float) -> void:
	_place()
	_refresh_left -= dt
	if _refresh_left <= 0.0:
		_refresh_left = REFRESH_S
		_refresh()

## The tip's pill: its top edge at `top` (this control's space, the safe top included), under `below` while they show
## (ToastLayer.anchor_pill: the host's top bar).
func place_tip(top: float, below: Array = []) -> void:
	_tip.anchor_pill(top, below)

## The player's own save as last read: their parcel, the save, the server's time now. The dot, the rows done (kept as the
## farm keeps them) and an open phone's rows follow it.
func show_save(block: String, save: Dictionary, now_ms: int) -> void:
	block_id = block
	farm = save
	clock_offset_ms = now_ms - _device_ms()
	var local := PhoneSeen.read(seen_path, block_id)
	seen_task = local.seen
	tasks_reached = local.reached
	if not farm.is_empty():
		# As the farm's _refresh_tasks: the count followed both ways (only Sell an egg holds itself up, ParcelTasks).
		var done := Tasks.done_count(farm, server_now(), tasks_reached)
		if done != tasks_reached:
			tasks_reached = done
			PhoneSeen.write(seen_path, block_id, seen_task, tasks_reached)
	_refresh()

## show_save from what the map handed the space (ARG; save_arg()); nothing with none.
func show_arg(arg) -> void:
	if not arg is Dictionary or not (arg as Dictionary).get("farm") is Dictionary: return
	show_save(str(arg.get("block_id", "")), arg.farm, _device_ms() + int(arg.get("clock_offset", 0)))

## What the map hands a space under ARG: the player's parcel, its save as last read and the server's clock then.
static func save_arg(block: String, save: Dictionary, now_ms: int) -> Dictionary:
	return {"block_id": block, "farm": save.duplicate(true), "clock_offset": now_ms - _device_ms()}

func server_now() -> int:
	return _device_ms() + clock_offset_ms

static func _device_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)

## The current task, not yet seen here or anywhere else: the dot.
func fresh() -> bool:
	var current := Tasks.current(farm, server_now(), tasks_reached)
	return not current.is_empty() and current != seen_task

func _refresh() -> void:
	button.visible = not farm.is_empty()
	button.badge = fresh()
	if phone != null:
		var rows := Tasks.rows(farm, server_now(), tasks_reached)
		if rows != phone.tasks: phone.refresh(rows, {}, [])

# ---------------------------------------------------------------- where it stands

## The hit area right-aligned (the glass 12 in), its bottom FARM_BOTTOM over the safe bottom, or the glass YIELD_GAP over
## the host's control at the right when that reaches higher.
func _place() -> void:
	var bottom := size.y - FARM_BOTTOM - _safe_bottom()
	var top = yield_top.call() if yield_top.is_valid() else INF
	if (top is float or top is int) and float(top) < INF: bottom = minf(bottom, float(top) - YIELD_GAP + INSET)
	var at := Vector2(size.x - UiTokens.SIZE_SCREEN_EDGE + INSET - UiTokens.SIZE_TOUCH_MIN, bottom - UiTokens.SIZE_TOUCH_MIN)
	if button.position != at: button.position = at
	if phone != null and at != _phone_at: _place_phone()

## C-L5 as the farm's: right PHONE_RIGHT, its bottom PHONE_ABOVE_BUTTON over the glass, never past the safe top.
func _place_phone() -> void:
	_phone_at = button.position
	phone.place(Vector2(size.x - PHONE_RIGHT, button.position.y + INSET - PHONE_ABOVE_BUTTON),
		UiTokens.SIZE_SCREEN_SAFE_INSET + _safe_top())

func _safe_bottom() -> float:
	if safe_bottom >= 0.0: return safe_bottom
	return _safe().w

func _safe_top() -> float:
	return _safe().y

func _safe() -> Vector4:
	if not is_inside_tree() or not (OS.has_feature("android") or OS.has_feature("ios")): return Vector4.ZERO
	return UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(),
		get_viewport().get_visible_rect().size, 0.0)

# ---------------------------------------------------------------- the phone

## Opens the phone on `tab` (M-08), as the farm's: Tasks, Inbox or Collection. The current task counts as seen.
func open_phone(tab := TASKS_TAB) -> void:
	if phone != null or farm.is_empty() or not is_visible_in_tree(): return
	phone = (load(PHONE) as GDScript).new()
	phone.close_requested.connect(close_phone)
	phone.task_pressed.connect(_on_task_pressed)
	phone.closed.connect(_lower)
	add_child(phone)
	move_child(_tip, -1)
	_raise()
	phone.refresh(Tasks.rows(farm, server_now(), tasks_reached), {}, [])
	_place()
	_place_phone()
	phone.show_tab(tab)
	phone.open()
	_mark_seen()

## Closes the phone (M-09, input released at once). False when it was not open.
func close_phone() -> bool:
	if phone == null: return false
	phone.close()
	phone = null
	_phone_at = Vector2.INF
	return true

func phone_open() -> bool: return phone != null

## The open phone over everything its host drew after the key (the kitchen's drawer and dish card, V-2206): the key goes
## to the front of its host's layer, under the host's toast; its scrim takes every tap meanwhile.
func _raise() -> void:
	var host := get_parent()
	if host == null or _home_index >= 0: return
	_home_index = get_index()
	var front := host.get_child_count() - 1
	var toast := host.get_node_or_null(^"Toast")
	if toast != null and toast.get_index() > _home_index: front = toast.get_index() - 1
	host.move_child(self, front)

## Back to its place among the host's controls once the closed phone has played out, so they cover it again.
func _lower() -> void:
	if phone != null or _home_index < 0: return
	var host := get_parent()
	if host != null: host.move_child(self, mini(_home_index, host.get_child_count() - 1))
	_home_index = -1

## The current row tapped: the phone closes and the step's tip shows again; nothing else (C-85 ⑧-B, SEN-C-591#3 q4).
func _on_task_pressed(key: String) -> void:
	close_phone()
	if key == Tasks.current(farm, server_now(), tasks_reached): show_tip()

## The guide's line for the step now (the farm's card's), or on the map the map's line for it when it has one; HOME_TIP
## home_tip when the guide has none.
func tip_line() -> String:
	var now := server_now()
	if map_tips:
		var map_line := Guide.map_text(Guide.map_step(farm, now))
		if not map_line.is_empty(): return map_line
	var finished := Tasks.done_count(farm, now, tasks_reached) >= Tasks.TASKS.size()
	var line := Guide.text_for(Guide.step(farm, now, finished), farm, now)
	return home_tip if line.is_empty() else line

func show_tip() -> void:
	var line := tip_line()
	if not line.is_empty(): _tip.show_toast(line, ToastLayer.Severity.INFO)

func tip_layer() -> ToastLayer: return _tip

func _mark_seen() -> void:
	var current := Tasks.current(farm, server_now(), tasks_reached)
	if current.is_empty() or current == seen_task: return
	seen_task = current
	PhoneSeen.write(seen_path, block_id, seen_task, tasks_reached)
	button.badge = false
