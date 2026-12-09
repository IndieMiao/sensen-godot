extends CanvasLayer
## SEN-C-614: the card when this account signed in on another device (NetService.session_lost): the map's dialog look
## (dynamic_farm_map.gd _dialog, as `Quit game?`) with NetService.REPLACED_LINE and one primary REPLACED_OK. It stands over
## every page and loading layer; the scrim takes every touch and closes nothing. OK says `confirmed` once.

signal confirmed

const MapUi := preload("res://scenes/dynamic_farm/map_ui.gd")
const NetService := preload("res://modules/net/net_service.gd")
## Over AppRouter's loading layer (120) and the account / age pages (70, 71).
const LAYER := 125

var ok_button: Button
var _done := false

func _init() -> void:
	name = "SessionReplaced"
	layer = LAYER
	var overlay := Control.new()
	overlay.name = "Overlay"
	overlay.theme = MapUi.theme()
	overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(overlay)
	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = UiTokens.COLOR_SCRIM_MODAL
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(scrim)
	var center := CenterContainer.new()
	center.name = "Center"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	overlay.add_child(center)
	var frame := Control.new()
	frame.name = "Panel"
	frame.custom_minimum_size.x = MapUi.DIALOG_W
	center.add_child(frame)
	var box := PanelContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_stylebox_override("panel", MapUi.card_box(UiTokens.SPACE_S7, UiTokens.SPACE_S7))
	frame.add_child(box)
	box.minimum_size_changed.connect(func(): frame.custom_minimum_size.y = box.get_combined_minimum_size().y)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", int(UiTokens.SPACE_S4))
	box.add_child(column)
	var title := MapUi.wrap(MapUi.label(NetService.REPLACED_LINE, UiTokens.STYLE_TYPE_HEADLINE))
	title.name = "Title"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var gap := Control.new()
	gap.custom_minimum_size.y = UiTokens.SPACE_S2
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(gap)
	ok_button = MapUi.command(NetService.REPLACED_OK, UiTokens.BUTTON_CMD_PRIMARY)
	ok_button.name = "Ok"
	ok_button.pressed.connect(confirm)
	column.add_child(ok_button)

func _ready() -> void:
	UiMotion.panel_in(get_node("Overlay/Center/Panel"), get_node("Overlay/Scrim"))

## OK (or Android Back through NetService.take_back): once.
func confirm() -> void:
	if _done: return
	_done = true
	confirmed.emit()

func title_text() -> String:
	return (get_node("Overlay/Center/Panel").find_child("Title", true, false) as Label).text
