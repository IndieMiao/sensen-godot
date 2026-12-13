extends CanvasLayer
## SEN-C-749: the whole-screen card when the server says this build is older than its minimum version (HTTP 426
## update_required, NetService.update_required): the map's dialog look, as SEN-C-614's signed-in-elsewhere card, with
## NetService.UPDATE_LINE and one primary NetService.UPDATE_OK, no body (copy: PM's final words, SEN-C-45). It stands over
## every page, loading layer and that card; the scrim takes every touch and closes nothing. Update says `update` each time
## (Net opens the download url); the card stays, as P0's SYS-UPDATE: this build cannot play on.

signal update

const MapUi := preload("res://scenes/dynamic_farm/map_ui.gd")
const NetService := preload("res://modules/net/net_service.gd")
## Over AppRouter's loading layer (120), the account / age pages (70, 71) and the signed-in-elsewhere card (125).
const LAYER := 126

var update_button: Button

func _init() -> void:
	name = "UpdateRequired"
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
	var title := MapUi.wrap(MapUi.label(NetService.UPDATE_LINE, UiTokens.STYLE_TYPE_HEADLINE))
	title.name = "Title"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	var gap := Control.new()
	gap.custom_minimum_size.y = UiTokens.SPACE_S2
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(gap)
	update_button = MapUi.command(NetService.UPDATE_OK, UiTokens.BUTTON_CMD_PRIMARY)
	update_button.name = "Update"
	update_button.pressed.connect(func(): update.emit())
	column.add_child(update_button)

func _ready() -> void:
	UiMotion.panel_in(get_node("Overlay/Center/Panel"), get_node("Overlay/Scrim"))

func title_text() -> String:
	return (get_node("Overlay/Center/Panel").find_child("Title", true, false) as Label).text

## Every Label on the card (the title only: no body).
func texts() -> Array:
	return get_node("Overlay").find_children("*", "Label", true, false).map(func(l): return (l as Label).text)
