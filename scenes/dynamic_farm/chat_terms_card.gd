extends Control
## The card before the first chat (C-526; SEN-C-514 §4.4, after P0's first-launch consent, P0AccAge / P0AccConsent):
## over whatever opened it (the Friends panel, a message or the room's chat field), a full-screen scrim and a card 328
## wide in the middle — HOME-CHANGE-CONFIRM's frame (surface, 1 px border, radius 24, 16 in, 10 apart): the title
## (`Before you chat`, or P0's `We've updated our terms` when the player agreed to an older version), the one chat rule
## line (Body 14, secondary), the consent row (UiCheckbox: `I agree to the Terms of Service`, never ticked for the player,
## `Terms of Service` a link when the server names a page), then the key — `Agree to continue` (grey) till ticked, then
## `Continue` — and `Not now`. A tap on the scrim is `Not now`.
## answered(true) on Continue, answered(false) on Not now / the scrim; link_pressed on the link. It sends nothing itself:
## ParcelChatTerms posts the agreement and keeps the card up (busy) till the server answers.
## Copy settled by PM (SEN-C-45, C-526#15). English whatever the game's language, as the dynamic farm's other pages:
## the card and all under it never auto-translate, and the consent row's own tr() is off too (the zh_CN table has
## `Continue`, which showed `继续` on the key; C-526 V-1856).

signal answered(agreed: bool)
signal link_pressed

const TITLE := "Before you chat"
const UPDATED := "We've updated our terms"   # P0AccConsent.UPDATED
const RULE := "Be kind. No harassment, offensive messages or contact details. Players who break the rules get muted."
const AGREE := "I agree to the Terms of Service"
const LINK := "Terms of Service"
const AGREE_FIRST := "Agree to continue"     # P0AccAge.AGREE_FIRST
const CONTINUE := "Continue"                 # P0AccAge.CONTINUE
const NOT_NOW := "Not now"
const _CARD_W := 328.0
const _PAD := 16
const _GAP := 10
const _KEY_H := 48.0
const _SCRIM := Color(0.184, 0.227, 0.2, 0.32)

var card: PanelContainer
var title: Label
var consent: UiCheckbox
var go: UiCommandButton
var cancel: UiCommandButton
## While the agreement is on its way: the key pending, nothing else answers.
var busy := false: set = set_busy
var _closed := false

## updated: the player agreed to an older version; has_link: the server names the terms' page.
func _init(updated := false, has_link := false) -> void:
	name = "ChatTermsCard"
	theme = UiKit.theme()
	auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED   # inherited by every label and key below
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = _SCRIM
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.gui_input.connect(func(e: InputEvent): if UiKit.is_tap(e): _answer(false))
	add_child(scrim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	card = PanelContainer.new()
	card.name = "Card"
	card.custom_minimum_size.x = _CARD_W
	var sb := UiStyleBox.make(UiTokens.COLOR_SURFACE, 24.0, UiTokens.COLOR_BORDER, UiTokens.STROKE_DEFAULT).with_margins(_PAD, _PAD, _PAD, _PAD)
	sb.shadow_color = Color(0.18, 0.231, 0.2, 0.14)
	sb.shadow_size = 28.0
	sb.shadow_offset = Vector2(0, 10)
	card.add_theme_stylebox_override(&"panel", sb)
	center.add_child(card)
	var col := VBoxContainer.new()
	col.name = "Column"
	col.add_theme_constant_override(&"separation", _GAP)
	card.add_child(col)
	title = UiKit.label(UPDATED if updated else TITLE, UiTokens.STYLE_TITLE_XB20)
	title.name = "Title"
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title)
	var rule := UiKit.label(RULE, UiTokens.STYLE_BODY_R14, UiTokens.COLOR_SECONDARY)
	rule.name = "Rule"
	rule.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(rule)
	consent = UiCheckbox.new(AGREE, [LINK] if has_link else [])
	consent.name = "Consent"
	consent.set_message_translation(false)   # UiCheckbox writes its line through tr(): written again untranslated
	consent._write()
	consent.toggled.connect(func(_on: bool): _refresh())
	consent.link_pressed.connect(func(_i: int): if not busy: link_pressed.emit())
	col.add_child(consent)
	go = UiCommandButton.new(AGREE_FIRST)
	go.name = "Continue"
	go.custom_minimum_size.y = _KEY_H
	go.activated.connect(func(): if consent.checked: _answer(true))
	col.add_child(go)
	cancel = UiCommandButton.new(NOT_NOW, UiCommandButton.Kind.SECONDARY)
	cancel.name = "NotNow"
	cancel.custom_minimum_size.y = _KEY_H
	cancel.activated.connect(func(): _answer(false))
	col.add_child(cancel)
	_refresh()

## The version moved on while the card was up (the server's TERMS_OUTDATED): titled as updated, ticked again by the player.
func show_updated() -> void:
	title.text = UPDATED
	consent.checked = false
	_refresh()

func set_busy(v: bool) -> void:
	busy = v
	if go == null: return
	go.phase = CommandLifecycle.State.PENDING if v else CommandLifecycle.State.IDLE
	cancel.disabled = v
	_refresh()

func _refresh() -> void:
	go.label = CONTINUE if consent.checked else AGREE_FIRST
	go.disabled = not consent.checked

func _answer(yes: bool) -> void:
	if busy or _closed: return
	answered.emit(yes)

## Taken away with what it covered (the room left, the panel closed): whoever waits on it hears `Not now`.
func _exit_tree() -> void:
	if _closed: return
	_closed = true
	answered.emit(false)
