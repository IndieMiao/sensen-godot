class_name PlayKeys
extends Node
## C-604 (SEN-C-595): a computer's keyboard in the places one walks (one's own farm, a visited farm, the pier, the
## outpost), as an Android emulator passes it on. The keys are fixed and nothing on the screen names them (C-595#4):
## WASD or the arrows walk as the floating stick, Space or E is the main key, 1–5 the quick bar's tiles, B the bag,
## Tab the phone, Enter the room's chat, Esc is Android Back. The scene connects what it has; a key it has no use for
## does nothing. A focused text field keeps every key but Esc, still Back (V-2154: the chat drawer closes as with
## Android's Back); the walk and a held main key let go. Only the scene on top of AppRouter's stack listens.

signal moved(vector: Vector2)   ## The stick's value: x right, y down on the screen; length 1, or zero when let go.
signal action(down: bool)       ## Space / E pressed (true) and let go (false), as a finger on the main key.
signal slot(index: int)         ## 1–5 as 0–4: the quick bar's tiles from the left.
signal bag                      ## B
signal phone                    ## Tab
signal chat                     ## Enter

const WALK := {KEY_W: Vector2.UP, KEY_UP: Vector2.UP, KEY_S: Vector2.DOWN, KEY_DOWN: Vector2.DOWN,
	KEY_A: Vector2.LEFT, KEY_LEFT: Vector2.LEFT, KEY_D: Vector2.RIGHT, KEY_RIGHT: Vector2.RIGHT}
const ACTION := [KEY_SPACE, KEY_E]
const SLOTS := [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5]

## Whether the walk reaches the world now (nothing over it); unset: always. Checked every frame while a walk key is
## down, so a drawer opening stops the player and its closing lets the held key walk on.
var world := Callable()
var _held := {}   # walk key → its direction
var _vector := Vector2.ZERO
var _action_down := false

func _ready() -> void:
	set_process(false)

func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k == null: return
	var code := key_of(k)
	if not listening():
		let_go()
		# Esc stays Back in a field too (the chat drawer closes as with Android's Back): the field lets go first.
		var field := _typing()
		if field != null and code == KEY_ESCAPE and on_top():
			get_viewport().set_input_as_handled()
			if k.pressed and not k.echo and not _modified(k):
				field.release_focus()
				back()
		return
	if WALK.has(code):
		if k.pressed and not _modified(k): _held[code] = WALK[code]
		elif not k.pressed: _held.erase(code)
		_steer()
		get_viewport().set_input_as_handled()
		return
	if code in ACTION:
		if k.pressed and not k.echo and not _action_down and not _modified(k):
			_action_down = true
			action.emit(true)
		elif not k.pressed and _action_down:
			_action_down = false
			action.emit(false)
		get_viewport().set_input_as_handled()
		return
	var mapped := code in SLOTS or code in [KEY_B, KEY_TAB, KEY_ENTER, KEY_KP_ENTER, KEY_ESCAPE]
	if not mapped: return
	# Taken even when unused here: Tab must not move the focus, Enter not press a focused button.
	get_viewport().set_input_as_handled()
	if not k.pressed or k.echo or _modified(k): return
	if code in SLOTS: slot.emit(SLOTS.find(code))
	elif code == KEY_B: bag.emit()
	elif code == KEY_TAB: phone.emit()
	elif code == KEY_ESCAPE: back()
	else: chat.emit()

func _process(_delta: float) -> void:
	if not listening(): let_go()
	else: _steer()

func _notification(what: int) -> void:
	# The key-ups go elsewhere meanwhile.
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]: let_go()

## The key's place on a US keyboard (WASD on any layout), else what it types.
static func key_of(k: InputEventKey) -> Key:
	return k.physical_keycode if k.physical_keycode != KEY_NONE else k.keycode

static func _modified(k: InputEventKey) -> bool:
	return k.ctrl_pressed or k.alt_pressed or k.meta_pressed

## Keys reach this scene: it is on top and no text field has the focus.
func listening() -> bool:
	return on_top() and _typing() == null

## The text field typed in (it keeps the keys, Esc aside), else null.
func _typing() -> Control:
	if not is_inside_tree(): return null
	var focus := get_viewport().gui_get_focus_owner()
	return focus if focus is LineEdit or focus is TextEdit else null

## This scene is AppRouter's top one (or nothing is stacked).
func on_top() -> bool:
	if not is_inside_tree(): return false
	var router := get_node_or_null(^"/root/AppRouter")
	var top: Node = router.call(&"top_instance") if router != null and router.has_method(&"top_instance") else null
	if top == null: top = get_tree().current_scene
	return top == null or top == self or top.is_ancestor_of(self)

## Android Back, as the system's own: every node hears it (AppRouter, a modal stack), the top scene first closes a layer.
func back() -> void:
	get_tree().root.propagate_notification(NOTIFICATION_WM_GO_BACK_REQUEST)

## Lets go of every key held: the player stops, a held main key is released.
func let_go() -> void:
	_held.clear()
	_steer()
	if _action_down:
		_action_down = false
		action.emit(false)

func walking() -> bool: return not _vector.is_zero_approx()

func _steer() -> void:
	var sum := Vector2.ZERO
	for direction: Vector2 in _held.values(): sum += direction
	var v := Vector2(signf(sum.x), signf(sum.y)).normalized()
	if not v.is_zero_approx() and world.is_valid() and not bool(world.call()): v = Vector2.ZERO
	set_process(not _held.is_empty())
	if v == _vector: return
	_vector = v
	moved.emit(v)
