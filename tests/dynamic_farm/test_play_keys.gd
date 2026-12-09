extends SceneTree
## C-604 (SEN-C-595): PlayKeys, a computer's keyboard in the places one walks. WASD and the arrows walk as the stick
## (x right, y down, one length; two keys a diagonal; let go, zero); Space and E press and let go of the main key; 1–5
## are tiles 0–4, B the bag, Tab the phone, Enter (either) the chat; Esc is Android Back for every node. The keys are
## taken (Tab moves no focus, Enter presses no focused button); others pass. A focused text field keeps every key but
## Esc, which is still Back (V-2154), and the walk and main key let go; Ctrl / Alt / Meta with a key do nothing; a covered world stops the walk and a held
## key walks on once it is clear; only the scene on top of the router listens; the app going away lets go.
const Keys = preload("res://tests/dynamic_farm/keys_fixture.gd")
const RouterFixture = preload("res://tests/dynamic_farm/app_router_fixture.gd")
var checks := 0
var failures := 0

class Router extends Node:
	var top: Node
	var backs := 0
	func top_instance() -> Node: return top
	func _notification(what: int) -> void:
		if what == NOTIFICATION_WM_GO_BACK_REQUEST: backs += 1

## What PlayKeys said, in order.
class Heard extends RefCounted:
	var said: Array = []
	func listen(k: PlayKeys) -> void:
		k.moved.connect(func(v: Vector2): said.append(["moved", v]))
		k.action.connect(func(down: bool): said.append(["action", down]))
		k.slot.connect(func(i: int): said.append(["slot", i]))
		k.bag.connect(func(): said.append(["bag"]))
		k.phone.connect(func(): said.append(["phone"]))
		k.chat.connect(func(): said.append(["chat"]))
	func take() -> Array:
		var out := said
		said = []
		return out

## A node under the scene that would see a key nobody took.
class Leftover extends Node:
	var keys: Array = []
	func _unhandled_input(e: InputEvent) -> void:
		if e is InputEventKey: keys.append((e as InputEventKey).keycode)

func _initialize() -> void:
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("FAIL " + label)

func _run() -> void:
	var router := Router.new()
	var real_router := RouterFixture.install(root, router)
	var scene := Control.new()
	scene.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(scene)
	router.top = scene
	var keys := PlayKeys.new()
	scene.add_child(keys)
	var left := Leftover.new()
	scene.add_child(left)
	var heard := Heard.new()
	heard.listen(keys)
	await process_frame

	# The walk.
	_check(Keys.push(root, KEY_W, true), "W is taken")
	_check(heard.take() == [["moved", Vector2.UP]], "W walks up the screen")
	Keys.push(root, KEY_W, true, true)
	_check(heard.take().is_empty(), "W held (its repeats) says nothing more")
	Keys.push(root, KEY_D, true)
	var diagonal: Array = heard.take()
	_check(diagonal.size() == 1 and (diagonal[0][1] as Vector2).is_equal_approx(Vector2(1, -1).normalized()), "W and D: up and right, one length (%s)" % [diagonal])
	Keys.push(root, KEY_W, false)
	_check(heard.take() == [["moved", Vector2.RIGHT]], "W let go: right")
	Keys.push(root, KEY_D, false)
	_check(heard.take() == [["moved", Vector2.ZERO]], "all let go: the player stops")
	for c in [[KEY_UP, Vector2.UP], [KEY_DOWN, Vector2.DOWN], [KEY_LEFT, Vector2.LEFT], [KEY_RIGHT, Vector2.RIGHT],
			[KEY_A, Vector2.LEFT], [KEY_S, Vector2.DOWN]]:
		Keys.push(root, c[0], true)
		var heard_now := heard.take()
		Keys.push(root, c[0], false)
		_check(heard_now == [["moved", c[1]]] and heard.take() == [["moved", Vector2.ZERO]], "%s walks %s" % [OS.get_keycode_string(c[0]), c[1]])
	Keys.push(root, KEY_W, true)
	Keys.push(root, KEY_UP, true)
	Keys.push(root, KEY_W, false)
	_check(heard.take() == [["moved", Vector2.UP]], "W and Up both up: one up, still up with Up held")
	Keys.push(root, KEY_UP, false)
	heard.take()
	Keys.push(root, KEY_A, true)
	Keys.push(root, KEY_D, true)
	_check(heard.take() == [["moved", Vector2.LEFT], ["moved", Vector2.ZERO]], "left and right cancel out")
	Keys.push(root, KEY_A, false)
	Keys.push(root, KEY_D, false)
	heard.take()

	# The main key.
	_check(Keys.push(root, KEY_SPACE, true), "Space is taken")
	Keys.push(root, KEY_SPACE, true, true)
	Keys.push(root, KEY_SPACE, false)
	_check(heard.take() == [["action", true], ["action", false]], "Space presses and lets go once, its repeats nothing")
	Keys.tap(root, KEY_E)
	_check(heard.take() == [["action", true], ["action", false]], "E is the main key too")

	# The other keys.
	for i in 5: Keys.tap(root, [KEY_1, KEY_2, KEY_3, KEY_4, KEY_5][i])
	_check(heard.take() == [["slot", 0], ["slot", 1], ["slot", 2], ["slot", 3], ["slot", 4]], "1–5 are the tiles 0–4")
	Keys.tap(root, KEY_B)
	Keys.tap(root, KEY_TAB)
	Keys.tap(root, KEY_ENTER)
	Keys.tap(root, KEY_KP_ENTER)
	_check(heard.take() == [["bag"], ["phone"], ["chat"], ["chat"]], "B the bag, Tab the phone, Enter (either) the chat")
	Keys.push(root, KEY_B, true)
	Keys.push(root, KEY_B, true, true)
	Keys.push(root, KEY_B, false)
	_check(heard.take() == [["bag"]], "B held opens once")
	Keys.tap(root, KEY_ESCAPE)
	_check(router.backs == 1 and heard.take().is_empty(), "Esc is Android Back, heard as the system's own (%d)" % router.backs)
	_check(left.keys.is_empty(), "the keys were taken: nothing reached the scene's unhandled input (%s)" % [left.keys])
	Keys.tap(root, KEY_Q)
	Keys.tap(root, KEY_6)
	_check(left.keys == [KEY_Q, KEY_Q, KEY_6, KEY_6] and heard.take().is_empty(), "other keys pass on (%s)" % [left.keys])
	left.keys.clear()

	# Ctrl / Alt / Meta.
	for mod in ["ctrl_pressed", "alt_pressed", "meta_pressed"]:
		for code in [KEY_W, KEY_SPACE, KEY_B]:
			var e := Keys.event(code, true)
			e.set(mod, true)
			root.push_input(e)
			Keys.push(root, code, false)
	_check(heard.take().filter(func(s): return s != ["moved", Vector2.ZERO]).is_empty(), "with Ctrl, Alt or Meta a key does nothing")

	# A text field.
	var field := LineEdit.new()
	scene.add_child(field)
	await process_frame
	Keys.push(root, KEY_D, true)
	Keys.push(root, KEY_SPACE, true)
	heard.take()
	field.grab_focus()
	field.edit()
	Keys.tap(root, KEY_W)
	_check(heard.take() == [["moved", Vector2.ZERO], ["action", false]], "a field taking the focus: the walk and the main key let go")
	for code in [KEY_A, KEY_S, KEY_D, KEY_E, KEY_1, KEY_B, KEY_SPACE]: Keys.tap(root, code)
	Keys.tap(root, KEY_TAB)
	Keys.tap(root, KEY_ENTER)
	_check(heard.take().is_empty() and router.backs == 1, "in the field no key walks, presses or opens anything")
	_check(field.text == "wasde1b ", "the field took the typing (%s)" % field.text)
	field.grab_focus()
	field.edit()
	Keys.push(root, KEY_ESCAPE, true)
	Keys.push(root, KEY_ESCAPE, true, true)
	Keys.push(root, KEY_ESCAPE, false)
	_check(router.backs == 2 and not field.has_focus() and heard.take().is_empty(),
		"Esc in the field is still Back, once, and the field lets go (V-2154) (%d)" % router.backs)
	await process_frame
	Keys.push(root, KEY_D, true)
	_check(heard.take() == [["moved", Vector2.RIGHT]], "the field let go: D walks again")
	Keys.push(root, KEY_D, false)
	heard.take()

	# A covered world.
	var covered := [true]
	keys.world = func() -> bool: return not covered[0]
	Keys.push(root, KEY_W, true)
	_check(heard.take().is_empty(), "covered: W walks no one")
	covered[0] = false
	await process_frame
	await process_frame
	_check(heard.take() == [["moved", Vector2.UP]], "uncovered with W still held: up")
	covered[0] = true
	await process_frame
	await process_frame
	_check(heard.take() == [["moved", Vector2.ZERO]], "covered again: the player stops")
	Keys.push(root, KEY_W, false)
	await process_frame
	_check(heard.take().is_empty() and not keys.is_processing(), "let go: nothing more, no frame watched")
	keys.world = Callable()

	# Another scene on top.
	Keys.push(root, KEY_W, true)
	heard.take()
	var other := Node.new()
	root.add_child(other)
	router.top = other
	await process_frame
	_check(heard.take() == [["moved", Vector2.ZERO]], "a scene pushed over: the player stops")
	Keys.tap(root, KEY_B)
	Keys.tap(root, KEY_ESCAPE)
	_check(heard.take().is_empty() and router.backs == 2, "under another scene no key is heard, Esc included")
	router.top = scene
	await process_frame
	Keys.push(root, KEY_W, false)
	heard.take()

	# The app going away.
	Keys.push(root, KEY_S, true)
	Keys.push(root, KEY_E, true)
	heard.take()
	keys.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(heard.take() == [["moved", Vector2.ZERO], ["action", false]], "the app losing the focus lets go of S and E")
	Keys.push(root, KEY_S, false)
	Keys.push(root, KEY_E, false)
	_check(heard.take().is_empty(), "their late key-ups say nothing")

	other.free()
	scene.free()
	RouterFixture.restore(root, router, real_router)
	print("PLAY_KEYS checks=%d failures=%d" % [checks, failures])
	quit(1 if failures else 0)
