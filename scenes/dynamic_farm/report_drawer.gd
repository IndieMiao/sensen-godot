extends UiDrawer
## Report's reason drawer in the dynamic farm's rooms (C-330; C-327 D-819 2E / 2F): the title `Report <name>` with ✕,
## one row per fixed reason (ParcelSafetyApi.REASONS: no free text), single choice — the chosen row on
## `action/primaryTint`, rows 46 high —, `Reports are private. <name> won't know it was you.` and the primary key:
## `Choose a reason` (unavailable) until one is chosen, then `Submit report`. ✕ closes it and sends nothing; while
## the server answers the key shows the dots (PENDING) and the drawer stays usable. The host sends (`submitted`) and
## closes it; a failure leaves it open with the reason still chosen (2D: the toast only).

signal submitted(reason: String)

const Api := preload("res://modules/dynamic_farm/parcel_safety_api.gd")
const P0Names := preload("res://modules/p0/p0_names.gd")
const HEIGHT := 400.0
const ROW_H := 46.0
const TITLE := "Report %s"
const PRIVATE := "Reports are private. %s won't know it was you."
const CHOOSE := "Choose a reason"
const SUBMIT := "Submit report"
const _TITLE_W := 280.0   # the title row less the ✕

var who := ""
var reason := ""
var title: Label
var close: UiCloseButton
var submit: UiCommandButton
var rows := {}   # reason id → its row

func _init(who_: String) -> void:
	super(HEIGHT)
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
	for r in Api.REASONS: list.add_child(_row(str(r.id), str(r.text)))
	body.add_child(list)
	var note := UiKit.label(PRIVATE % who, UiTokens.STYLE_CAPTION_R12, UiTokens.COLOR_SECONDARY)
	note.name = "Private"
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
	title.text = P0Names.title(TITLE, who, title.get_theme_font(&"font"), title.get_theme_font_size(&"font_size"), _TITLE_W)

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
	row.gui_input.connect(func(e: InputEvent): if P0Ui.is_tap(e): choose(id))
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
		dot.draw_arc(c, 9.0, 0.0, TAU, 32, UiTokens.COLOR_PRIMARY if on else UiTokens.COLOR_BORDER, 2.0, true)
		if on: dot.draw_circle(c, 5.0, UiTokens.COLOR_PRIMARY))
	line.add_child(dot)
	var l := UiKit.label(text, UiTokens.STYLE_BODY_B14)
	l.name = "Text"
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(l)
	rows[id] = row
	return row
