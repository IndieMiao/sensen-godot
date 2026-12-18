extends UiDrawer
## Report's reason drawer in the dynamic farm's rooms (C-330; C-327 D-819 2E / 2F): the title `Report <name>` with ✕,
## one row per fixed reason (ParcelSafetyApi.REASONS: no free text), single choice — the chosen row on
## `action/primaryTint`, rows 46 high —, `Reports are private. <name> won't know it was you.` and the primary key:
## `Choose a reason` (unavailable) until one is chosen, then `Submit report`. ✕ closes it and sends nothing; while
## the server answers the key shows the dots (PENDING) and the drawer stays usable. The host sends (`submitted`) and
## closes it; a failure leaves it open with the reason still chosen (2D: the toast only).
## C-530 (SEN-C-515 D-1388 5A): opened from the room's chat with the person's latest lines, it lists the chat's reasons
## (`Offensive chat` among them, ParcelSafetyApi.CHAT_REASONS) and under them `Attach messages`: a row a line (40 high, a
## 20 tick box radius 6 — `action/primary` with a white tick when on —, the line cut to one row, its time at the right),
## latest first, the pressed line ticked. attached() is what is sent: the ticked lines' ids.

signal submitted(reason: String)

const Api := preload("res://modules/dynamic_farm/parcel_safety_api.gd")
const P0Names := preload("res://modules/p0/p0_names.gd")
const ChatFont := preload("res://modules/dynamic_farm/chat_font.gd")
const HEIGHT := 400.0
const ROW_H := 46.0
const ATTACH := "Attach messages"
const ATTACH_ROW_H := 40.0
const TICK := 20.0
const YESTERDAY := "Yesterday"
const TITLE := "Report %s"
const PRIVATE := "Reports are private. %s won't know it was you."
const CHOOSE := "Choose a reason"
const SUBMIT := "Submit report"
const _TITLE_W := 280.0   # the title row less the ✕
## SEN-C-542 (D-1453 5E): a teammate's reasons. `Offensive chat` goes as offensive_message (SEN-C-642,
## ParcelVoiceTeamApi.report): counted for the text chat's automatic mute, not the voice ban (C-638#33).
const VOICE_REASONS := [
	{"id": "harassment", "text": "Harassment"},
	{"id": "offensive_voice", "text": "Offensive voice chat"},
	{"id": "offensive_message", "text": "Offensive chat"},
	{"id": "cheating", "text": "Cheating or bots"},
	{"id": "offensive_name", "text": "Offensive name"},
	{"id": "other", "text": "Something else"},
]

var who := ""
var reason := ""
var title: Label
var close: UiCloseButton
var submit: UiCommandButton
var rows := {}   # reason id → its row
## C-530: the chat's lines [{msg, text, at, on}] and their tick boxes (msg → Control).
var lines: Array = []
var ticks := {}

## `chat` (C-525, a private chat): the chat's reasons even with no lines of theirs to attach.
## `voice` (SEN-C-542, a teammate from the voice team zone, D-1453 5E): VOICE_REASONS, `Offensive voice chat` second, none
## chosen (it counts toward the automatic voice ban, so it is never picked for the player).
func _init(who_: String, lines_: Array = [], chat := false, voice := false) -> void:
	lines = lines_.duplicate(true)
	var reasons: Array = VOICE_REASONS if voice else Api.CHAT_REASONS if chat or not lines.is_empty() else Api.REASONS
	super(HEIGHT + ROW_H * (reasons.size() - Api.REASONS.size()) + (28.0 + ATTACH_ROW_H * lines.size() if not lines.is_empty() else 0.0))
	who = who_
	name = "ReportDrawer"
	pad = UiTokens.SPACE_PAGE
	var head := HBoxContainer.new()
	head.name = "Head"
	title = UiKit.label("", UiTokens.STYLE_TITLE_XB20)
	title.name = "Title"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # a name inside (never translated)
	head.add_child(title)
	close = UiCloseButton.new()
	close.name = "Close"
	close.pressed.connect(func(): close_requested.emit())
	head.add_child(close)
	body.add_child(head)
	var list := VBoxContainer.new()
	list.name = "Reasons"
	list.add_theme_constant_override(&"separation", 0)
	for r in reasons: list.add_child(_row(str(r.id), str(r.text)))
	body.add_child(list)
	if not lines.is_empty(): body.add_child(_attach_list())
	var note := UiKit.label(PRIVATE % who, UiTokens.STYLE_CAPTION_R12, UiTokens.COLOR_SECONDARY)
	note.name = "Private"
	ChatFont.fit_name(note, note.text, &"regular")   # C-888: a Chinese name on iOS, Noto Sans SC behind Nunito
	note.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(note)
	submit = UiCommandButton.new(SUBMIT, UiCommandButton.Kind.PRIMARY)
	submit.name = "Submit"
	submit.sends = true
	submit.activated.connect(func(): if reason != "": submitted.emit(reason))
	body.add_child(submit)
	_mark()

func _ready() -> void:
	super._ready()
	ChatFont.fit_name(title, who)   # C-888: before it is measured
	title.text = P0Names.title(TITLE, who, title.get_theme_font(&"font"), title.get_theme_font_size(&"font_size"), _TITLE_W)

## The ticked lines' ids (C-530), the order shown; [] without lines.
func attached() -> Array:
	return lines.filter(func(l): return bool(l.on)).map(func(l): return int(l.msg))

func tick(msg: int) -> void:
	if submit.is_busy(): return
	for l in lines:
		if int(l.msg) == msg: l.on = not bool(l.on)
	if ticks.has(msg): (ticks[msg] as Control).queue_redraw()

func _attach_list() -> Control:
	var box := VBoxContainer.new()
	box.name = "Attach"
	box.add_theme_constant_override(&"separation", 0)
	var head := UiKit.label(ATTACH, UiTokens.STYLE_CAPTION_XB12, UiTokens.COLOR_SECONDARY)
	head.name = "Title"
	head.custom_minimum_size.y = 28.0
	head.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	box.add_child(head)
	for l in lines:
		var msg := int(l.msg)
		var row := HBoxContainer.new()
		row.name = "Line_%d" % msg
		row.custom_minimum_size.y = ATTACH_ROW_H
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		row.add_theme_constant_override(&"separation", UiTokens.SPACE_WITHIN)
		row.gui_input.connect(func(e: InputEvent): if UiKit.is_tap(e): tick(msg))
		var t := Control.new()
		t.name = "Tick"
		t.custom_minimum_size = Vector2(TICK, TICK)
		t.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		t.draw.connect(func():
			var on := lines.any(func(x): return int(x.msg) == msg and bool(x.on))
			var sb := StyleBoxFlat.new()
			sb.set_corner_radius_all(6)
			sb.anti_aliasing = true
			if on: sb.bg_color = UiPalette.primary()
			else:
				sb.bg_color = UiTokens.COLOR_SURFACE_RAISED
				sb.border_color = UiTokens.COLOR_BORDER
				sb.set_border_width_all(2)
			t.draw_style_box(sb, Rect2(Vector2.ZERO, t.size))
			if on: t.draw_polyline(PackedVector2Array([Vector2(5, 10.5), Vector2(8.5, 14), Vector2(15, 6.5)]), UiTokens.COLOR_TEXT_ON_DARK, 2.0, true))
		row.add_child(t)
		ticks[msg] = t
		var text := UiKit.label(str(l.text).replace("\n", " "), UiTokens.STYLE_BODY_B14)
		text.name = "Text"
		text.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text.clip_text = true
		row.add_child(text)
		var when := UiKit.label(time_text(int(l.at)), UiTokens.STYLE_C11_XB, UiTokens.COLOR_SECONDARY)
		when.name = "Time"
		when.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
		when.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(when)
		box.add_child(row)
	return box

## A line's time as the figure writes it: `14:20` today (the phone's local time, 24 h), `Yesterday`, else `Dec 3`.
static func time_text(unix_ms: int, now_ms := -1) -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var now := now_ms if now_ms >= 0 else int(Time.get_unix_time_from_system() * 1000.0)
	var at := Time.get_datetime_dict_from_unix_time(floori(unix_ms / 1000.0) + bias)
	var day := floori((unix_ms / 1000.0 + bias) / 86400.0)
	var this_day := floori((now / 1000.0 + bias) / 86400.0)
	if day == this_day: return "%02d:%02d" % [int(at.hour), int(at.minute)]
	if day == this_day - 1: return YESTERDAY
	const MONTHS := ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
	return "%s %d" % [MONTHS[int(at.month) - 1], int(at.day)]

func choose(id: String) -> void:
	if submit.is_busy() or not rows.has(id): return
	reason = id
	_mark()

## The key's dots while the server answers (2F); false puts it back (a failure keeps the choice, 2D).
func set_pending(on: bool) -> void:
	submit.phase = CommandLifecycle.State.PENDING if on else CommandLifecycle.State.IDLE

func _mark() -> void:
	for id in rows:
		var row: PanelContainer = rows[id]
		var on: bool = id == reason
		row.add_theme_stylebox_override(&"panel", UiStyleBox.make(UiTokens.COLOR_ACTION_PRIMARY_TINT if on else Color(0, 0, 0, 0), 12.0))
		(row.find_child("Dot", true, false) as Control).queue_redraw()
	submit.reason = "" if reason != "" else CHOOSE
	submit.label = SUBMIT

func _row(id: String, text: String) -> PanelContainer:
	var row := PanelContainer.new()
	row.name = "Reason_" + id
	row.custom_minimum_size.y = ROW_H
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.gui_input.connect(func(e: InputEvent): if UiKit.is_tap(e): choose(id))
	var line := HBoxContainer.new()
	line.add_theme_constant_override(&"separation", UiTokens.SPACE_WITHIN)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)
	var dot := Control.new()
	dot.name = "Dot"
	dot.custom_minimum_size = Vector2(20, 20)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dot.draw.connect(func():
		var c := dot.size * 0.5
		var on := reason == id
		dot.draw_arc(c, 9.0, 0.0, TAU, 32, UiPalette.primary() if on else UiTokens.COLOR_BORDER, 2.0, true)
		if on: dot.draw_circle(c, 5.0, UiPalette.primary()))
	line.add_child(dot)
	var l := UiKit.label(text, UiTokens.STYLE_BODY_B14)
	l.name = "Text"
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(l)
	rows[id] = row
	return row
