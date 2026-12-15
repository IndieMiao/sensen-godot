extends Control
## SEN-C-818 (design SEN-C-799 v4 §1.3, §1.4, §2.1, owner SEN-Q-1290 A, SEN-Q-1284): the lock card over the bag (the farm's, the
## cottage's) or Jasmine's counter, opened by a long press on what she buys. A full-screen layer: `scrim/modal` under a centred
## card built as the Flatten card is (320 wide, `surface`, radius 16, 16 all round). Top to bottom: the item's 40 icon and its
## name (no subtitle); one centred row, the closed lock and the stepper − N + (no `Lock` label, no `/ 12`: SEN-Q-1284); the two
## keys. Nothing locked yet: `Cancel` · `Lock`, the stepper from what is held (1 to the rules' top); already locked: `Unlock` ·
## `Save`, from the lock (0 to the top). The lock is not capped by what is held. Held ends step on (UiStepper.hold_repeat).
## Lock / Save / Unlock send `set_lock` at once through `send` (one item, one command; Unlock sends 0): the key pressed shows
## three dots, the other key and the stepper are still. Answered yes: `saved(item, count)` and the card closes. Refused or
## lost: the card stays, the stepper back to the lock saved, `Couldn't save` in red under it, the keys live again.
## A scrim tap, Cancel or Back (back()) closes it with nothing saved; while a save is out they wait for its answer.
## The hosts show the toast (`Egg ×5 locked` / `Egg unlocked`) and redraw from the answered save.

signal saved(item: String, count: int)
signal closed

const AnimalsSheet := preload("res://scenes/dynamic_farm/animals_sheet.gd")
const LOCK_GLYPH := preload("res://assets/ui/kit_icons/lock_closed.svg")
## Player-facing English (LOCK-23), as PM finalised it on SEN-C-799#19 per SEN-C-45 (README §7 T4–T14).
const COPY := {
	"cancel": "Cancel", "lock": "Lock", "unlock": "Unlock", "save": "Save", "failed": "Couldn't save",
	"locked_toast": "%s ×%d locked", "unlocked_toast": "%s unlocked",
	"name_locked": "%s · %d locked", "counter_locked": "%d locked", "all_locked": "All locked",
}
const CARD_W := 320.0
const ICON := 40.0
const GLYPH := 16.0

var item_id := ""
## The lock saved now (0: none); the card's mode and what a failure goes back to.
var saved_count := 0
var editing := false
## Callable(command: Dictionary) -> Dictionary, awaited: the host's quiet send (its reply adopted, no toast of its own).
var send := Callable()
var pending := false
var scrim: ColorRect
var card: PanelContainer
var stepper: UiStepper
var error_label: Label
## [left key, right key]: Cancel · Lock, or Unlock · Save.
var keys: Array[UiCommandButton] = []
var _center: CenterContainer
var _closing := false

## `held` the count in the bag (the first lock's start), `saved_` the lock now, `top` the rules' lock_max.
func _init(id: String, title: String, icon: Texture2D, held: int, saved_: int, top: int, send_: Callable) -> void:
	name = "LockLayer"
	item_id = id
	saved_count = maxi(0, saved_)
	editing = saved_count > 0
	send = send_
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim = ColorRect.new()
	scrim.name = "Scrim"
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = UiTokens.COLOR_SCRIM_MODAL
	scrim.gui_input.connect(func(e: InputEvent):
		if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed: cancel())
	add_child(scrim)
	card = PanelContainer.new()
	card.name = "LockCard"
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.custom_minimum_size.x = CARD_W
	card.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_SURFACE, UiTokens.RADIUS_CARD)
		.with_margins(UiTokens.SPACE_PAGE, UiTokens.SPACE_PAGE, UiTokens.SPACE_PAGE, UiTokens.SPACE_PAGE))
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", UiTokens.SPACE_S8)
	card.add_child(col)
	var head := HBoxContainer.new()
	head.name = "Head"
	head.add_theme_constant_override(&"separation", 10)
	col.add_child(head)
	var pic := UiKit.icon(icon, ICON)
	pic.name = "Icon"
	head.add_child(pic)
	var title_label := UiKit.label(title, UiTokens.STYLE_ROW_TITLE_XB15)
	title_label.name = "Title"
	title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(title_label)
	var row := HBoxContainer.new()
	row.name = "Count"
	row.add_theme_constant_override(&"separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(row)
	var g := UiKit.icon(LOCK_GLYPH, GLYPH)
	g.name = "Lock"
	g.modulate = UiTokens.COLOR_TEXT_PRIMARY
	g.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(g)
	stepper = UiStepper.new(maxi(1, top))
	stepper.name = "Stepper"
	stepper.hold_repeat = true
	stepper.min_value = 0 if editing else 1
	stepper.value = saved_count if editing else clampi(held, 1, maxi(1, top))
	row.add_child(stepper)
	error_label = UiKit.label(COPY.failed, UiTokens.STYLE_C13_XB, UiTokens.COLOR_ACTION_DANGER)
	error_label.name = "SaveFailed"
	error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	error_label.visible = false
	col.add_child(error_label)
	var key_row := HBoxContainer.new()
	key_row.name = "Keys"
	key_row.add_theme_constant_override(&"separation", 8)
	col.add_child(key_row)
	var left := UiCommandButton.new(COPY.unlock if editing else COPY.cancel, UiCommandButton.Kind.SECONDARY)
	left.name = "Unlock" if editing else "Cancel"
	left.sends = editing
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.activated.connect(func(): commit(0, 0) if editing else cancel())
	key_row.add_child(left)
	var right := UiCommandButton.new(COPY.save if editing else COPY.lock, UiCommandButton.Kind.PRIMARY)
	right.name = "Save" if editing else "Confirm"
	right.sends = true
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.activated.connect(func(): commit(stepper.value, 1))
	key_row.add_child(right)
	keys = [left, right]
	_center = CenterContainer.new()
	_center.name = "Center"
	_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center.add_child(card)
	add_child(_center)

func _ready() -> void:
	UiMotion.panel_in(_center, scrim)   # M-04: the scrim fades in, the card grows from its centre

## Sends the lock `count` (the key `index` pressed shows the dots). Yes: saved() and the card closes. No: back to the lock saved.
func commit(count: int, index: int) -> void:
	if pending or _closing or not send.is_valid(): return
	pending = true
	error_label.visible = false
	_hold(index)
	var result: Variant = await send.call({"type": "set_lock", "item": item_id, "count": count})
	if not is_instance_valid(self) or _closing: return
	pending = false
	_unhold()
	if result is Dictionary and bool(result.get("ok", false)):
		saved.emit(item_id, count)
		close()
		return
	stepper.value = saved_count
	error_label.visible = true

## Cancel, a scrim tap: closes with nothing saved (a save already out waits for its answer).
func cancel() -> void:
	if pending: return
	close()

## Android Back: as Cancel; true (taken) while the card is up.
func back() -> bool:
	if _closing: return false
	cancel()
	return true

func close() -> void:
	if _closing: return
	_closing = true
	pending = false
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center.propagate_call(&"set_mouse_filter", [Control.MOUSE_FILTER_IGNORE])
	closed.emit()
	if is_inside_tree(): UiMotion.panel_out(_center, scrim, queue_free)
	else: queue_free()

func is_closing() -> bool: return _closing

## The key pressed shows three dots (the Animals sheet's purchase hold); the other and the stepper are still.
func _hold(index: int) -> void:
	stepper.process_mode = Node.PROCESS_MODE_DISABLED
	stepper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for b in stepper.find_children("*", "Button", true, false): (b as Button).disabled = true
	for i in keys.size():
		var key := keys[i]
		var mine := i == index
		key.phase = CommandLifecycle.State.PENDING if mine else CommandLifecycle.State.SUBMITTING   # still, no visual change
		if mine:
			key.set_meta(&"label", key.label)
			key.label = ""
			var dots: Control = AnimalsSheet._Dots.new()
			dots.name = "Dots"
			dots.set_anchors_preset(Control.PRESET_FULL_RECT)
			dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
			if key.kind == UiCommandButton.Kind.SECONDARY: dots.modulate = UiTokens.COLOR_SECONDARY
			key.add_child(dots)

func _unhold() -> void:
	stepper.process_mode = Node.PROCESS_MODE_INHERIT
	for key in keys:
		key.phase = CommandLifecycle.State.IDLE
		if key.has_meta(&"label"):
			key.label = str(key.get_meta(&"label"))
			key.remove_meta(&"label")
		var dots := key.get_node_or_null("Dots")
		if dots != null:
			key.remove_child(dots)
			dots.queue_free()
	stepper.value = stepper.value   # the ends' grey follows the value again (_refresh)
	stepper.set_max_value(stepper.max_value)

## Whether the key `index` shows the dots (tests, frames).
func holding(index: int) -> bool: return index < keys.size() and keys[index].get_node_or_null("Dots") != null
