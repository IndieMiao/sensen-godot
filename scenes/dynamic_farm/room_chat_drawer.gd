extends UiDrawer
## C-530: the room channel's drawer (SEN-C-515 D-1388 图 4, 4C–4E; README §2), opened from the chat bar's pill
## (parcel_room_chat.gd) in the room's safety layer's stack, as the people drawer: `surface/paper`, top radius 20 (the
## kit's drawer), `scrim/drawer`, the title `<place> · Layer <n>` with `Close` at its right and a line under it. The
## lines are private chat's bubbles (README §2): 236 at most, 14, 8 / 12 in, radius 16 with the corner by the tail 6;
## another's white with `elevation/e1` and their name over it (12 ExtraBold `text/secondary`), the player's own on
## `action/primaryTint` at the right. Sending: 0.6 opacity and a small clock; not sent: a Ø20 `action/danger` "!" at its
## left and `Not sent · tap to retry` under it (12 ExtraBold danger), a tap sends it again. The field (64 high, paper,
## a line over it): a 44 pill (`surface/raised`, 1.5 `#CFCBBE`, 2 `action/primary` focused), placeholder `Message`, and
## the Ø44 send key (`action/primary` with words, `action/disabled` without; while TOO_FAST's wait runs, disabled with a
## 2.5 `action/primary` arc and the seconds left). Muted, the field is a `surface/sunken` strip: a lock and
## `You can't chat until <time>`. The field and the keyboard sit over the drawer: with the keyboard up the drawer's top
## rises to under the HUD's second row (the chat's top_limit) and its foot to the keyboard's top, the latest lines still
## in view. A long press (LONG_PRESS_MS) on another's line outlines it (2 `action/primary`) and opens a small white menu
## beside it with `Report` only (4D); a tap off it closes it. Nothing typed is kept when the drawer goes.
## C-572 (C-530's V-2011, the drawer open in a busy room): refresh() keeps a sent line's row without comparing it again.
## C-828 (SEN-C-826, the owner's SEN-Q-1329): rooms no longer open this drawer (the public screen types straight in, the
## drawer shell went to the private chat, chat_page.gd's drawer); its strip pieces (SendKey, FIELD_H, FIELD_EDGE) and the
## keyboard helpers (keyboard_px, sync_ime, forget_ime) serve the room chat's typing strip and the chat page.

const PeopleDrawer := preload("res://scenes/p0/panels/p0_people_drawer.gd")
const ChatFont := preload("res://modules/dynamic_farm/chat_font.gd")
const CLOCK_ICON := preload("res://assets/ui/icons/lucide/clock-3.svg")
const LOCK_ICON := preload("res://assets/ui/icons/lucide/lock-keyhole.svg")
const SEND_ICON := preload("res://assets/ui/icons/lucide/send.svg")

const HEIGHT := 480.0
const BUBBLE_W := 236.0
const BUBBLE_RADIUS := 16
const TAIL_RADIUS := 6
const LINE_GAP := 8
const NAME_GAP := 2
const BAR_H := 64.0
const FIELD_H := 44.0
const FIELD_EDGE := Color("CFCBBE")
const SEND := 44.0
const SEND_ICON_PX := 20.0
const ARC_W := 2.5
const DANGER_DOT := 20.0
const LONG_PRESS_MS := 450
const PRESS_SLOP := 10.0
const MENU_ROW_H := 44.0
const REPORT := "Report"
const CLOSE := "Close"

var chat: Control
var title: Label
var close: UiNavButton
var list: VBoxContainer
var scroll: TouchScrollContainer
var field_bar: PanelContainer
var field: LineEdit
var send_key: Control
var muted_strip: PanelContainer
var muted_label: Label
## The open long-press menu: {holder, menu, key}; {} none.
var menu := {}
var _rows := {}   # line key → its row
var _press := {}  # a press on another's line: {key, at, ms}
var _shown_keys: Array = []
var _field_style: StyleBoxFlat
var _wait := -1

func _init(chat_: Control) -> void:
	super(HEIGHT)
	chat = chat_
	name = "ChatDrawer"
	pad = UiTokens.SPACE_PAGE
	var head := HBoxContainer.new()
	head.name = "Head"
	title = UiKit.label(chat.call("title"), UiTokens.STYLE_TITLE_XB20)
	title.name = "Title"
	title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(title)
	close = PeopleDrawer._key(CLOSE)
	close.name = "Close"
	close.pressed.connect(func(): close_requested.emit())
	head.add_child(close)
	body.add_child(head)
	body.add_child(PeopleDrawer._line())
	scroll = TouchScrollContainer.new()
	scroll.name = "Scroll"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	list = VBoxContainer.new()
	list.name = "Lines"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override(&"separation", LINE_GAP)
	scroll.add_child(list)
	_build_field()
	close_requested.connect(func(): if is_instance_valid(chat): chat.call("_close_drawer"))
	refresh()

func _ready() -> void:
	safe_bottom = float(chat.get("safe_bottom"))
	super._ready()

# ---------------------------------------------------------------- the field
func _build_field() -> void:
	field_bar = PanelContainer.new()
	field_bar.name = "Field"
	field_bar.custom_minimum_size.y = BAR_H
	var bg := StyleBoxFlat.new()
	bg.bg_color = UiTokens.COLOR_SURFACE_PAPER
	bg.border_color = UiTokens.COLOR_BORDER
	bg.border_width_top = 1
	bg.content_margin_top = 10
	bg.content_margin_bottom = 10
	field_bar.add_theme_stylebox_override(&"panel", bg)
	body.add_child(field_bar)
	var row := HBoxContainer.new()
	row.name = "Row"
	row.add_theme_constant_override(&"separation", 8)
	field_bar.add_child(row)
	field = LineEdit.new()
	field.name = "Input"
	field.placeholder_text = chat.get("PLACEHOLDER")
	field.max_length = int(chat.get("MAX_CHARS"))
	field.custom_minimum_size.y = FIELD_H
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	field.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	field.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	field.select_all_on_focus = false
	field.keep_editing_on_text_submit = true   # return sends and the keyboard stays for the next line (V-2055)
	field.add_theme_font_override(&"font", UiKit.font(&"bold"))
	field.add_theme_font_size_override(&"font_size", 14)
	field.add_theme_color_override(&"font_color", UiTokens.COLOR_TEXT)
	field.add_theme_color_override(&"font_placeholder_color", UiTokens.COLOR_TEXT_MUTED)
	field.add_theme_color_override(&"caret_color", UiPalette.primary())
	_field_style = StyleBoxFlat.new()
	_field_style.bg_color = UiTokens.COLOR_SURFACE_RAISED
	_field_style.set_corner_radius_all(int(FIELD_H * 0.5))
	_field_style.content_margin_left = 16
	_field_style.content_margin_right = 16
	_field_style.anti_aliasing = true
	for s in [&"normal", &"focus", &"read_only"]: field.add_theme_stylebox_override(s, _field_style)
	field.focus_entered.connect(_restyle_field)
	field.focus_exited.connect(_restyle_field)
	field.focus_entered.connect(forget_ime)   # SEN-C-582: a fresh read of the keyboard as it comes up / goes down
	field.focus_exited.connect(forget_ime)
	field.text_changed.connect(func(_t):
		ChatFont.fit(field, field.text)
		_refresh_send())
	field.text_submitted.connect(func(_t): _send())
	row.add_child(field)
	send_key = SendKey.new()
	send_key.name = "Send"
	send_key.pressed.connect(_send)
	row.add_child(send_key)
	muted_strip = PanelContainer.new()
	muted_strip.name = "Muted"
	muted_strip.custom_minimum_size.y = FIELD_H
	muted_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	muted_strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ms := StyleBoxFlat.new()
	ms.bg_color = UiTokens.COLOR_SURFACE_SUNKEN
	ms.set_corner_radius_all(int(FIELD_H * 0.5))
	ms.content_margin_left = 16
	ms.content_margin_right = 16
	muted_strip.add_theme_stylebox_override(&"panel", ms)
	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", 8)
	muted_strip.add_child(line)
	var lock := UiKit.icon(LOCK_ICON, 16)
	lock.modulate = UiTokens.COLOR_TEXT_MUTED
	lock.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(lock)
	muted_label = UiKit.label("", UiTokens.STYLE_C13_XB, UiTokens.COLOR_TEXT_MUTED)
	muted_label.name = "Text"
	muted_label.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	muted_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	muted_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(muted_label)
	muted_strip.visible = false
	row.add_child(muted_strip)
	_restyle_field()

func _restyle_field() -> void:
	var on := field.has_focus()
	_field_style.border_color = UiPalette.primary() if on else FIELD_EDGE
	_field_style.set_border_width_all(2 if on else 1)   # README's 1.5 at rest: 1 here (no half pixels in a StyleBoxFlat)
	field.queue_redraw()

## The field (the toasts sit over it).
func input_bar() -> Control: return field_bar

## C-604: Enter opened the drawer from the keyboard: the field takes the focus and the typing.
func type_in() -> void:
	if not field.is_visible_in_tree() or not field.editable: return
	field.grab_focus()
	field.edit()

## Words a refusal hands back (FILTERED, TOO_FAST, TERMS_REQUIRED): in the field again to change and send.
func keep_text(text: String) -> void:
	field.text = text
	field.caret_column = text.length()
	ChatFont.fit(field, text)
	sync_ime(field)
	_refresh_send()

func _send() -> void:
	if not send_key.get("armed"): return
	if bool(chat.call("send", field.text)):
		field.text = ""
		ChatFont.fit(field, "")   # the placeholder back in Nunito alone
		sync_ime(field)
		_refresh_send()

## Tests: (args: Array) -> void, given what DisplayServer.virtual_keyboard_show would be called with, in its place.
static var ime_sync := Callable()

## SEN-C-525 (V-2035): the field's words changed under the system keyboard (cleared after a send, handed back after a
## refusal). Android's keyboard keeps its own copy of what is being typed (the word half typed, its suggestions): not
## told, it went on from the old words, and a suggestion tapped wrote them into the next message. While the field is
## typed in, the keyboard is given the field's words and caret again, exactly as LineEdit does when it takes the focus:
## the caret only, no selection end (V-2055: with an end given, Godot's GodotTextInputWrapper took the next change for
## a selection being replaced and sent one backspace for a whole word, `hiyo` → `hi you` read `hiy you`).
static func sync_ime(f: LineEdit) -> void:
	if not f.has_focus() or not f.is_inside_tree(): return
	var args := [f.text, f.get_global_rect(), f.virtual_keyboard_type as DisplayServer.VirtualKeyboardType, f.max_length, f.caret_column]
	if ime_sync.is_valid():
		ime_sync.call(args)
		return
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): DisplayServer.callv(&"virtual_keyboard_show", args)

## SEN-C-525 (V-2055): the system keyboard's height in px. Godot's own figure (virtual_keyboard_get_height) moves only
## while Android animates the keyboard (Godot.kt's WindowInsetsAnimation callback); after a sign-in in
## the same run it stayed 0 with the keyboard up, till the app was started again. Reading 0, the window's own keyboard
## inset is read instead through Godot's AndroidRuntime: the decor view's root insets, less its bottom padding (the
## system bars Godot already keeps clear, as Godot.kt counts it), at most every IME_READ_MS.
## SEN-C-582 (V-2061 ②): the window's figure is kept only while Godot reads 0 (a positive figure from Godot drops it), and
## a field taking or losing the focus reads it afresh (forget_ime), so the bar does not wait out the last read's
## IME_READ_MS to stand on a keyboard coming up or to come down with the field's focus. Callers read only while their
## field has the focus (V-2061 ①: the room drawer too), so nothing goes through JNI while no one types.
## Why Godot reads 0 (SEN-C-589, docs/plans/C-589.md): Godot 4.7.2 writes the height only from onProgress of its
## WindowInsetsAnimation callback on the activity's decor view, and the callback stays there. The Android 17 emulator's
## ViewRootImpl hands onProgress to the views only while its count of started insets animations is above 0: +1 when an
## animation's onStart goes out, -1 when its onEnd does. Moving the focus from one LineEdit to another with the keyboard
## up makes Godot hide and show the keyboard a few ms apart, before the next frame: the hide's animation is cancelled
## before its onStart and InsetsController still sends its onEnd, so the count drops to -1 and never comes back. For the
## rest of that window's life onPrepare / onStart / onEnd arrive but no onProgress, and Godot's figure stays where it was
## (mostly 0: a sign-in form has two fields, so a run that signed in has done it; a run started signed in has not). Not
## ours to repair; the window's own inset (this fallback) keeps the input bars over the keyboard.
const IME_READ_MS := 200
## Tests: () -> int, in place of the window's inset.
static var ime_inset := Callable()
## Tests: () -> int, in place of Godot's own figure (DisplayServer.virtual_keyboard_get_height).
static var godot_px := Callable()
static var _ime_read_ms := -100000
static var _ime_px := 0
static var _ime_reported := false

static func keyboard_px() -> int:
	var px := 0
	if godot_px.is_valid(): px = int(godot_px.call())
	elif DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): px = DisplayServer.virtual_keyboard_get_height()
	if px > 0:
		_ime_px = 0   # Godot has it again: no old window figure kept for when it reads 0 next
		if not _ime_reported and not godot_px.is_valid() and Engine.has_singleton("AndroidRuntime"):
			_ime_reported = true   # the healthy run's line, to set beside a failing run's (V-2097, V-2086's note)
			print("CHAT_IME_DIAG godot=%d %s" % [px, ime_report()])
		return px
	if not ime_inset.is_valid() and not Engine.has_singleton("AndroidRuntime"): return 0
	var now := Time.get_ticks_msec()
	if now - _ime_read_ms >= IME_READ_MS:
		_ime_read_ms = now
		var was := _ime_px
		_ime_px = maxi(0, int(ime_inset.call()) if ime_inset.is_valid() else _window_ime_inset())
		# for logcat (V-2055): Godot said 0, the window said otherwise
		if _ime_px != was: print("CHAT_IME godot=0 window=%d" % _ime_px)
		if _ime_px > 0 and not _ime_reported and not ime_inset.is_valid():
			_ime_reported = true
			print("CHAT_IME_DIAG godot=0 " + ime_report())
	return _ime_px

## A field took or lost the focus: the next read is a fresh one.
static func forget_ime() -> void:
	_ime_read_ms = -100000

## SEN-C-582 / C-589: for logcat, once a run — the first time a keyboard is up, whether Godot has its height
## (`godot=<px>`, a healthy run) or only the window does (`godot=0`): the activity and decor view, the decor's bottom
## padding, a control read, and every view in the window that holds a WindowInsetsAnimation callback
## (View.mListenerInfo.mWindowInsetsAnimationCallback; AndroidX's ProxyCallback holds Godot's `Godot$onInitRenderView$2`
## in mCompat, its startBottom / endBottom the figures the last animation's onPrepare / onStart took, and in mAnimations /
## mTmpRunningAnimations what onPrepare..onEnd hold and what the last onProgress was given, as <typeMask>@<fraction>).
## C-589: C-582's probe read fields with `Field.get(view)`, which from GDScript is Godot's own Object.get (C-128), not
## Java's, and gave null for any field: `get(mContext)` keeps that read on a field never null, as the control, beside
## the same field read through a getter handle (_java_field). Release Android refuses reflection on
## mWindowInsetsAnimationCallback (hidden API, blocked): there a view's entry is `listener-info` only. Each step that
## gives nothing says which: `view=?<last class>` (the View class not reached), `field=?<name>` (the field not given).
static func ime_report() -> String:
	if not Engine.has_singleton("AndroidRuntime"): return "no-android"
	var activity = Engine.get_singleton("AndroidRuntime").getActivity()
	var window = activity.getWindow() if activity != null else null
	var decor = window.getDecorView() if window != null else null
	if decor == null: return "no-decor"
	var out := "activity=%s decor=%s pad=%s" % [str(activity.hashCode()), str(decor.hashCode()), str(decor.getPaddingBottom())]
	var view = decor.getClass()
	var group = null
	var seen := "none"
	while view != null and str(view.getName()) != "android.view.View":
		seen = str(view.getName())
		if seen == "android.view.ViewGroup": group = view
		view = view.getSuperclass()
	if view == null or group == null: return out + " view=?" + seen
	var context_field = view.getDeclaredField("mContext")
	if context_field == null: return out + " field=?mContext"
	context_field.setAccessible(true)
	out += " get(mContext)=" + _java_name(context_field.get(decor))   # the C-582 read: Godot's Object.get
	var context = _java_field(view, "mContext", decor)
	if not context[0]: return out + " field=?mContext(handle)"
	out += " mContext=" + _java_name(context[1])
	# every view of the window, the decor view first; at most IME_REPORT_VIEWS
	var found := []
	var queue := [decor]
	var walked := 0
	while not queue.is_empty() and walked < IME_REPORT_VIEWS:
		var v = queue.pop_front()
		walked += 1
		var cb := _insets_callback(view, v)
		if cb.begins_with("field=?"): return out + " " + cb
		if cb != "": found.append("%s#%s:%s" % [str(v.getClass().getName()), str(v.hashCode()), cb])
		if bool(group.isInstance(v)):
			for i in int(v.getChildCount()): queue.append(v.getChildAt(i))
	return out + " views=%d callbacks=[%s]" % [walked, ", ".join(found)]

const IME_REPORT_VIEWS := 400

## One view's WindowInsetsAnimation callback for ime_report: "" (none), its class, and AndroidX's wrapped callback
## behind it with Godot's startBottom / endBottom when it is Godot's; `listener-info` where the callback cannot be read.
static func _insets_callback(view_class, v) -> String:
	var info = _java_field(view_class, "mListenerInfo", v)
	if not info[0]: return "field=?mListenerInfo"
	if info[1] == null: return ""
	var cb = _java_field(info[1].getClass(), "mWindowInsetsAnimationCallback", info[1])
	if not cb[0]: return "listener-info"
	if cb[1] == null: return ""
	var out := str(cb[1].getClass().getName())
	var inner = _java_field(cb[1].getClass(), "mCompat", cb[1])   # AndroidX WindowInsetsAnimationCompat.Impl30.ProxyCallback
	if not inner[0] or inner[1] == null: return out
	out += "/" + str(inner[1].getClass().getName())
	if str(inner[1].getClass().getName()) == "org.godotengine.godot.Godot$onInitRenderView$2":
		out += "(start=%s end=%s)" % [str(inner[1].getStartBottom()), str(inner[1].getEndBottom())]
	# ProxyCallback's own record: mAnimations (onPrepare adds, onEnd removes) and mTmpRunningAnimations (what the last
	# onProgress was given), each animation as <typeMask>@<fraction>
	for name in ["mAnimations", "mTmpRunningAnimations"]:
		var held = _java_field(cb[1].getClass(), name, cb[1])
		if not held[0]: out += " %s=?" % name
		elif held[1] == null: out += " %s=null" % name
		else:
			var parts := []
			var it = (held[1].values() if name == "mAnimations" else held[1]).iterator()
			while it != null and bool(it.hasNext()):
				var a = it.next()
				parts.append("%s@%s" % [str(a.getTypeMask()), str(a.getFraction())] if a != null else "null")
			out += " %s=[%s]" % [name, ",".join(parts)]
	return out

## A declared field of `owner` (a java.lang.Class) read on `object`: [false, null] when the field is not given, else
## [true, value]. Field.get is Godot's own Object.get from GDScript (C-128), so through a getter handle.
static func _java_field(owner, name: String, object) -> Array:
	var field = owner.getDeclaredField(name) if owner != null else null
	if field == null: return [false, null]
	field.setAccessible(true)
	var getter = JavaClassWrapper.wrap("java.lang.invoke.MethodHandles").publicLookup().unreflectGetter(field)
	if getter == null: return [false, null]
	return [true, getter.invokeWithArguments(JavaClassWrapper.wrap("java.util.Collections").singletonList(object))]

static func _java_name(value) -> String:
	if value == null: return "null"
	if value is Object: return str(value.getClass().getName())
	return type_string(typeof(value))

static func _window_ime_inset() -> int:
	if int(OS.get_version().split(".")[0]) < 11: return 0   # WindowInsets.Type is Android 11 (API 30) on
	var activity = Engine.get_singleton("AndroidRuntime").getActivity()
	var window = activity.getWindow() if activity != null else null
	var decor = window.getDecorView() if window != null else null
	var insets = decor.getRootWindowInsets() if decor != null else null
	if insets == null: return 0
	var ime = JavaClassWrapper.wrap("android.view.WindowInsets$Type").ime()
	if ime == null or not bool(insets.isVisible(ime)): return 0
	var box = insets.getInsets(ime)
	if box == null: return 0
	# android.graphics.Insets has public fields only: read `bottom` through reflection (getInt, not Godot's own get)
	var field = box.getClass().getField("bottom")
	var bottom = field.getInt(box) if field != null else null
	var padding = decor.getPaddingBottom()
	if not (bottom is int) or not (padding is int): return 0
	return bottom - padding

func _refresh_send() -> void:
	var wait := int(chat.call("waiting_s"))
	send_key.set("wait", wait)
	send_key.set("armed", wait == 0 and field.text.strip_edges() != "")

# ---------------------------------------------------------------- the lines
## The chat's lines again (a line in, an answer, the roster, a mute): rebuilt; held at the latest when it was there.
func refresh() -> void:
	if not is_instance_valid(chat): return
	title.text = str(chat.call("title"))
	var muted := bool(chat.call("muted"))
	field.visible = not muted
	send_key.visible = not muted
	muted_strip.visible = muted
	muted_label.text = str(chat.call("muted_text")) if muted else ""
	if muted and field.has_focus(): field.release_focus()
	var all: Array = chat.get("lines")
	var keys := all.map(func(l): return int(l.key))
	var at_end := scroll.get_v_scroll_bar().value >= scroll.get_v_scroll_bar().max_value - scroll.size.y - 4.0
	# Rows are kept while their line is as it was (a busy room adds a line every second or two: only that one is built).
	# A sent line never changes again, so its row is kept without comparing (C-572: 100 looks a line in a busy room).
	var kept := {}
	for l in all:
		var key := int(l.key)
		var row: Control = _rows.get(key)
		if row == null: continue
		if (l.state == "sent" and row.get_meta(&"sent", false)) or row.get_meta(&"look", "") == _look(l): kept[key] = row
	if not menu.is_empty() and not kept.has(int(menu.key)): close_menu()
	for key in _rows:
		if not kept.has(key):
			var gone: Control = _rows[key]
			list.remove_child(gone)
			gone.queue_free()
	_rows = kept
	for i in all.size():
		var key := int(all[i].key)
		if not _rows.has(key):
			_rows[key] = _line_row(all[i])
			list.add_child(_rows[key])
		if (_rows[key] as Control).get_index() != i: list.move_child(_rows[key], i)
	var grew := keys != _shown_keys
	_shown_keys = keys
	_refresh_send()
	if grew or at_end: _to_end.call_deferred()

func _to_end() -> void:
	if not is_inside_tree(): return
	await get_tree().process_frame
	scroll.scroll_vertical = int(scroll.get_v_scroll_bar().max_value)

func _line_row(l: Dictionary) -> Control:
	var mine := bool(l.mine)
	var row := HBoxContainer.new()
	row.name = "Line_%d" % int(l.key)
	row.alignment = BoxContainer.ALIGNMENT_END if mine else BoxContainer.ALIGNMENT_BEGIN
	row.add_theme_constant_override(&"separation", 6)
	var failed := str(l.state) == "failed"
	if failed:
		var dot := DangerDot.new()
		dot.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.add_child(dot)
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", NAME_GAP)
	row.add_child(col)
	if not mine:
		var who := UiKit.label(str(l.name), UiTokens.STYLE_C12_XB, UiTokens.COLOR_TEXT_SECONDARY)
		who.name = "Name"
		who.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		who.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		who.custom_minimum_size.x = 0
		ChatFont.fit(who, who.text, &"extrabold")   # players' words and names: Noto Sans SC behind Nunito (C-741)
		col.add_child(who)
	var bubble := PanelContainer.new()
	bubble.name = "Bubble"
	bubble.mouse_filter = Control.MOUSE_FILTER_STOP
	bubble.size_flags_horizontal = Control.SIZE_SHRINK_END if mine else Control.SIZE_SHRINK_BEGIN
	bubble.add_theme_stylebox_override(&"panel", _bubble_style(mine, false))
	var text := UiKit.label(str(l.text), UiTokens.STYLE_BODY_B14)
	text.name = "Text"
	text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ChatFont.fit(text, text.text)
	var natural := text.get_theme_font(&"font").get_string_size(text.text, HORIZONTAL_ALIGNMENT_LEFT, -1, text.get_theme_font_size(&"font_size")).x
	text.custom_minimum_size.x = minf(ceilf(natural) + 1.0, BUBBLE_W - 24.0)
	if str(l.state) == "sending":
		var line := HBoxContainer.new()
		line.add_theme_constant_override(&"separation", 4)
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		line.add_child(text)
		var clock := UiKit.icon(CLOCK_ICON, 12)
		clock.name = "Sending"
		clock.modulate = UiTokens.COLOR_TEXT_MUTED
		clock.size_flags_vertical = Control.SIZE_SHRINK_END
		line.add_child(clock)
		bubble.add_child(line)
		bubble.modulate.a = 0.6
	else: bubble.add_child(text)
	col.add_child(bubble)
	var key := int(l.key)
	if failed:
		var note := UiKit.label(str(chat.get("NOT_SENT")), UiTokens.STYLE_C12_XB, UiTokens.COLOR_ACTION_DANGER)
		note.name = "NotSent"
		note.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		col.add_child(note)
		bubble.gui_input.connect(func(e: InputEvent): if UiKit.is_tap(e): chat.call("retry", key))
	elif not mine and int(l.msg) > 0:
		bubble.gui_input.connect(func(e: InputEvent): _press_input(e, key, bubble))
	row.set_meta(&"look", _look(l))
	row.set_meta(&"sent", str(l.state) == "sent" and int(l.msg) > 0)
	return row

## What a line's row shows (its row is built again when this changes).
static func _look(l: Dictionary) -> String:
	return "%s|%s|%s|%s" % [l.state, l.name, l.text, int(l.msg) > 0]

func _bubble_style(mine: bool, picked: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTokens.COLOR_ACTION_PRIMARY_TINT if mine else UiTokens.COLOR_SURFACE_RAISED
	sb.set_corner_radius_all(BUBBLE_RADIUS)
	if mine: sb.corner_radius_bottom_right = TAIL_RADIUS
	else: sb.corner_radius_bottom_left = TAIL_RADIUS
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	sb.anti_aliasing = true
	if not mine:
		sb.shadow_color = UiTokens.ELEVATION_E1_COLOR
		sb.shadow_size = int(UiTokens.ELEVATION_E1_BLUR * 0.5)
		sb.shadow_offset = Vector2(0, UiTokens.ELEVATION_E1_OFFSET_Y)
	if picked:
		sb.border_color = UiPalette.primary()
		sb.set_border_width_all(2)
	return sb

func row(key: int) -> Control: return _rows.get(key)

# ---------------------------------------------------------------- long press → Report (4D)
func _press_input(e: InputEvent, key: int, bubble: Control) -> void:
	if (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT) or e is InputEventScreenTouch:
		if e.pressed:
			_press = {"key": key, "at": e.position, "ms": Time.get_ticks_msec()}
			_hold(key, bubble, int(_press.ms))
		else: _press = {}
	elif (e is InputEventMouseMotion or e is InputEventScreenDrag) and not _press.is_empty():
		if (e.position - (_press.at as Vector2)).length() > PRESS_SLOP: _press = {}

func _hold(key: int, bubble: Control, ms: int) -> void:
	await get_tree().create_timer(LONG_PRESS_MS / 1000.0).timeout
	if _press.is_empty() or int(_press.key) != key or int(_press.ms) != ms or not is_instance_valid(bubble): return
	_press = {}
	open_menu(key, bubble)

## The `Report` menu beside another's line `key` (its bubble outlined), over the drawer; a tap off it closes it.
func open_menu(key: int, bubble: Control) -> void:
	close_menu()
	if not is_instance_valid(bubble) or not is_inside_tree(): return
	bubble.add_theme_stylebox_override(&"panel", _bubble_style(false, true))
	var holder := Control.new()
	holder.name = "MenuHolder"
	holder.top_level = true
	holder.mouse_filter = Control.MOUSE_FILTER_STOP
	holder.position = Vector2.ZERO
	holder.size = get_viewport_rect().size
	holder.gui_input.connect(func(e: InputEvent): if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed: close_menu())
	add_child(holder)
	var m := PanelContainer.new()
	m.name = "Menu"
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiTokens.COLOR_SURFACE_RAISED
	sb.set_corner_radius_all(12)
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.shadow_color = UiTokens.ELEVATION_E2_COLOR
	sb.shadow_size = UiTokens.ELEVATION_E2_BLUR
	sb.shadow_offset = Vector2(0, UiTokens.ELEVATION_E2_OFFSET_Y)
	sb.anti_aliasing = true
	m.add_theme_stylebox_override(&"panel", sb)
	var item := UiKit.label(REPORT, UiTokens.STYLE_BODY_XB14)
	item.name = "Report"
	item.custom_minimum_size = Vector2(72, MENU_ROW_H)
	item.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	item.mouse_filter = Control.MOUSE_FILTER_STOP
	item.gui_input.connect(func(e: InputEvent): if UiKit.is_tap(e):
		close_menu()
		chat.call("report", key))
	m.add_child(item)
	holder.add_child(m)
	var r := bubble.get_global_rect()
	var s := m.get_combined_minimum_size()
	var view := get_viewport_rect().size
	var x := minf(r.end.x + 8.0, view.x - UiTokens.SPACE_PAGE - s.x)
	m.position = Vector2(x, clampf(r.position.y, 0.0, view.y - s.y))
	m.size = s
	menu = {"holder": holder, "menu": m, "key": key, "bubble": bubble}

func close_menu() -> void:
	if menu.is_empty(): return
	if is_instance_valid(menu.bubble): (menu.bubble as Control).add_theme_stylebox_override(&"panel", _bubble_style(false, false))
	if is_instance_valid(menu.holder): (menu.holder as Node).queue_free()
	menu = {}

func menu_node() -> Control: return menu.get("menu") if not menu.is_empty() else null

# ---------------------------------------------------------------- the keyboard
func _process(_dt: float) -> void:
	if not is_instance_valid(chat): return
	var wait := int(chat.call("waiting_s"))
	if wait != _wait:
		_wait = wait
		_refresh_send()
	var muted := bool(chat.call("muted"))
	if muted != muted_strip.visible or (muted and muted_label.text != str(chat.call("muted_text"))): refresh()
	_fit_keyboard()

## With the keyboard up (and the field focused) the drawer stands on it and reaches up to the chat's top_limit.
func _fit_keyboard() -> void:
	var kb := keyboard_height() if field.has_focus() else 0.0   # SEN-C-582 (V-2061 ①): read only while typed in
	var view_h := get_viewport_rect().size.y
	var base := float(chat.get("safe_bottom"))
	if kb > 0.0 and field.has_focus():
		if not is_equal_approx(safe_bottom, kb): safe_bottom = kb   # the field and its bar stand on the keyboard
		var h := view_h - float(chat.get("top_limit"))
		if not is_equal_approx(height, h): height = h
	else:
		if not is_equal_approx(safe_bottom, base): safe_bottom = base
		if not is_equal_approx(height, HEIGHT): height = HEIGHT

## Tests: () -> float, the keyboard's height in view units.
var keyboard := Callable()

func keyboard_height() -> float:
	if keyboard.is_valid(): return float(keyboard.call())
	if not is_inside_tree() or not DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD): return 0.0
	var px := keyboard_px()
	if px <= 0: return 0.0
	return float(px) * get_viewport_rect().size.y / maxf(1.0, float(DisplayServer.window_get_size().y))

func _exit_tree() -> void:
	close_menu()

## The send key: Ø44, `action/primary` with words in the field, `action/disabled` without; while a wait runs, disabled
## with the arc of what is left and the seconds.
class SendKey extends Control:
	signal pressed
	var armed := false:
		set(v):
			if v == armed: return
			armed = v
			queue_redraw()
	var wait := 0:
		set(v):
			if v == wait: return
			wait = v
			_wait_from = maxi(_wait_from, v) if v > 0 else 0
			queue_redraw()
	var _wait_from := 0

	func _init() -> void:
		custom_minimum_size = Vector2(SEND, SEND)
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_STOP
		set("accessibility_name", "Send")

	func _draw() -> void:
		var c := size * 0.5
		var r := SEND * 0.5
		draw_circle(c, r, UiPalette.primary() if armed else UiTokens.COLOR_ACTION_DISABLED, true, -1.0, true)
		if wait > 0:
			var left := float(wait) / float(maxi(1, _wait_from))
			draw_arc(c, r - ARC_W * 0.5, -PI * 0.5, -PI * 0.5 + TAU * left, 48, UiPalette.primary(), ARC_W, true)
			var f := UiKit.font(&"extrabold")
			var t := "%d" % wait
			var w := f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x
			draw_string(f, Vector2(c.x - w * 0.5, c.y + f.get_ascent(14) * 0.5 - 1.0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, UiTokens.COLOR_ACTION_DISABLED_INK)
		else:
			var px := SEND_ICON_PX
			draw_texture_rect(SEND_ICON, Rect2(c - Vector2(px, px) * 0.5, Vector2(px, px)), false)

	func _gui_input(e: InputEvent) -> void:
		var up: bool = (e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT and not e.pressed) or (e is InputEventScreenTouch and not e.pressed)
		if (e is InputEventMouseButton or e is InputEventScreenTouch): accept_event()
		if up and armed: pressed.emit()

## A Ø20 `action/danger` disc with a white "!" (a line not sent).
class DangerDot extends Control:
	func _init() -> void:
		name = "NotSentDot"
		custom_minimum_size = Vector2(DANGER_DOT, DANGER_DOT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var c := size * 0.5
		draw_circle(c, DANGER_DOT * 0.5, UiTokens.COLOR_ACTION_DANGER, true, -1.0, true)
		var f := UiKit.font(&"extrabold")
		var w := f.get_string_size("!", HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		draw_string(f, Vector2(c.x - w * 0.5, c.y + f.get_ascent(13) * 0.5 - 1.0), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, UiTokens.COLOR_TEXT_ON_DARK)
