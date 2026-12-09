extends RefCounted
## C-604: a computer's key as Android passes it on (keycode and physical keycode, the character it types), pushed
## through the root viewport as the platform does: _input first, then a focused control, then _unhandled_input.

static func event(code: Key, pressed: bool, echo := false) -> InputEventKey:
	var e := InputEventKey.new()
	e.keycode = code
	e.physical_keycode = code
	e.pressed = pressed
	e.echo = echo
	var text := OS.get_keycode_string(code)
	if text.length() == 1: e.unicode = text.to_lower().unicode_at(0)
	elif code == KEY_SPACE: e.unicode = 32
	return e

## Pushes one key event; returns whether something took it.
static func push(root: Window, code: Key, pressed: bool, echo := false) -> bool:
	root.push_input(event(code, pressed, echo))
	return root.is_input_handled()

## A press and its release.
static func tap(root: Window, code: Key) -> void:
	push(root, code, true)
	push(root, code, false)
