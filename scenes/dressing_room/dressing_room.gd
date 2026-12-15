extends Node3D
## The dressing room in UI v3 (C-108; C-85 page ②, owner-approved in Q-124; LOCK-22 lifted in C-82#19). The room,
## its camera and the 3D figure are as they were; the UI around them follows ②:
##   top bar   12 from the sides, safe top + 8: a glass ‹ Back, the `Dressing` name tag, a glass Reset (↺) and Done,
##             the primary pill (≥ 88 wide, 44 high); busy, Done reads `• • •` at the same width (Loading / Trying /
##             Saving before, ②-B) and the bar's other buttons hold
##   sheet     parts_panel.gd: the band with the hanger and the slot tabs, the slot's name, the Ø72 cells
##   leaving   with changes not saved, ‹ or Android Back ask first (leave_confirm.gd, ②-C): Save runs Done's save
##             and leaves, Discard leaves, ✕ / the scrim stay; with none it leaves at once
##   failures  a toast under the top bar (UiBarToast, ②-D), 4 s, a tap takes it away: `Couldn't save. Try again.`
##             (red bar; Done shakes ±4 three times in 200, M-02) and `Couldn't load %s. Previous look kept.`
##             (amber bar), the second under the first; a new choice clears them
## Saving: only Done writes (Avatar.save_outfit), the outfit save's format is untouched; with a parcel, the server keeps
## it too (SEN-C-507 `save_outfit`) and Done saves here only once the server has. A phone with no look saved starts
## from the one the server keeps once the shop is read, and saves nothing while it could not be read (SEN-C-552). The
## shop unread (offline when the room opened), Done reads it again first; still unread, nothing is saved and
## `Couldn't save. Try again.` (SEN-C-567).
## The shop (SEN-C-508; SEN-C-502 scheme A, the owner's Q-816; wardrobe_shop.gd): the coins and what the player owns
## come from the server when the room opens and from every answer after; nothing is counted here.
##   coins     a glass coins capsule (the HUD's) under Done, 12 from the right: `• • •` until the server answers;
##             none without a parcel or when the shop could not be read
##   bar       trying on a part on sale (free) puts the buy bar over the sheet (y +12 → 0, fades in 200; out 160):
##             its thumbnail, name, `✦ Effect`, price, and Buy, which asks first (shop_dialog.gd A-3); short of coins
##             the dialog's button is grey `Need N more coins` and the coins capsule edges red and shakes (A-4). While
##             it shows, the camera frames the figure above it, so shoes tried on are not under it (SEN-C-554); a part's
##             close framing (head, top, shoes) fits the whole part between the top bar and the bar (SEN-C-615), the
##             top's the whole outfit tried on down to its hem, pulled back as far as that needs (SEN-C-634)
##   bought    the server took the coins: the dialog and the bar go, the coins roll to the server's number (M-07,
##             400), the cell's tag turns to a tick, and `<name> is yours` (green); the part is the player's to wear
##             and save with Done. A failure: `Couldn't buy. Try again.` (red), the dialog stays to try again
##   Done      worn parts not owned: `Buy and save?` (A-7): Buy & save buys them and saves in one batch; Save without
##             them takes them off (each slot back to its default) and saves. The server refusing a part not owned
##             (PART_NOT_OWNED) asks the same. Nothing is saved half: here only after the server's yes
##   leaving   with parts not bought worn, the leave question lists them: Buy & save · price / Discard (A-8); Discard
##             goes back to the last saved look (the room's figure is a draft)
##   no shop   `Couldn't load the shop.` (amber) with Retry, until tapped; dressing goes on with the parts owned

const PartsPanel = preload("res://scenes/dressing_room/parts_panel.gd")
const LeaveConfirm = preload("res://scenes/dressing_room/leave_confirm.gd")
const ShopDialog = preload("res://scenes/dressing_room/shop_dialog.gd")
const WardrobeShop = preload("res://modules/avatar/wardrobe_shop.gd")
## SEN-C-856: an outfit's looks built for the room's way of drawing (avatar_fx_warmup.gd's room part), and what the map
## has not built yet.
const AvatarFxWarmup = preload("res://modules/avatar/avatar_fx_warmup.gd")
## SEN-C-856: held while the room is open (FarmWarmup.dressing), so the farm's warm-up builds nothing beside an outfit.
const FarmWarmup = preload("res://modules/dynamic_farm/farm_warmup.gd")
const RESET_ICON := preload("res://assets/ui/icons/lucide/rotate-ccw.svg")

@onready var anchor: Node3D = $RigAnchor
@onready var cam: DressingCamera = $Camera3D
@onready var safe_area: SafeAreaMargin = $UI/SafeArea
@onready var top_bar: HBoxContainer = $UI/SafeArea/VBox/TopBar
@onready var room_background: TextureRect = $RoomBackground/Scenery

## A tap on the figure (no drag) switches the framing between the whole figure and the open slot's part. The most a
## press may travel and still be a tap, in viewport units; past it, it is a drag that turns the figure.
const TAP_SLOP := 12.0
const DONE_MIN_W := 88.0
const BUSY_TEXT := "• • •"
const TOAST_GAP := 10.0       # top bar → the first toast (②-D: its top at 84 on a 640 screen)
const TOAST_HOLD_S := 4.0
const SHAKE_PX := 4.0
## The sheet's height: 41 % of the screen (262 on 640, ②-A), at least 240 and at most 300, plus the gesture bar.
const SHEET_RATIO := 0.41
const SHEET_MIN := 240.0
const SHEET_MAX := 300.0
## SEN-C-502 A-1 ①: the coins capsule 6 under the top bar.
const COINS_GAP := 6.0
## A-2 ⑤: the buy bar 10 over the sheet, 12 from the sides, 60 high.
const BAR_GAP := 10.0
const BAR_H := 60.0
## A back accessory tried on: the figure turns to show its back (SEN-C-502 README §8 ④: 200°, 320, cubic out).
const BACK_TURN_DEG := 200.0
const BACK_SLOTS: Array[StringName] = [&"backpack"]
## The player-facing lines (English; PM finalises them under SEN-C-45).
const BOUGHT := "%s is yours"
const BUY_FAILED := "Couldn't buy. Try again."
const SAVE_FAILED := "Couldn't save. Try again."
const LOAD_FAILED := "Couldn't load the shop."

var rig: AvatarRig
var parts_panel: Control
var drawer: Control
var back_button: Button
var restore_button: Button
var done_button: Button
var title_tag: UiTagPill
var toast_layer: Control
var leave_confirm: Control
var _dragging := false
var _drag_distance := 0.0
var _reframe_queued := false
var _reframe_animated := false
var _initial_ready := false
var _committing := false
## SEN-C-508: the shop (set before the room enters the tree to give it another server, as tests do).
var shop: RefCounted
var coins_pill: UiGlassCapsule
var _coins_flash: Panel
var buy_bar: Control
## The part the bar offers, and its slot ("" while it is away).
var bar_part := ""
var _bar_slot: StringName = &""
## The camera keeps clear of the bar (it is up, or coming): framed above it, not above the sheet.
var _bar_room := false
## The shop's question on screen (shop_dialog.gd), if any.
var shop_dialog: Control
var _coins_shown := -1
## SEN-C-552: the saved look the figure was dressed from (it changes once, when the shop brings the server's look to a
## phone with none saved).
var _base: AvatarConfig
var _turn_tween: Tween
var _safe_margins := Vector4(16.0, 16.0, 16.0, 16.0)
## The open slot's framing; after a tap back to the whole figure, the next tap returns to it.
var _slot_region: int = DressingCamera.Region.FULL


func _enter_tree() -> void:
	FarmWarmup.dressing = true


func _exit_tree() -> void:
	FarmWarmup.dressing = false


func _ready() -> void:
	$UI.add_child(_ui_root())
	_build_top_bar()
	drawer = PartsPanel.new()
	parts_panel = drawer
	drawer.theme = UiKit.theme()
	drawer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	$UI/Root.add_child(drawer)
	toast_layer = Control.new()
	toast_layer.name = "Toasts"
	toast_layer.theme = UiKit.theme()
	toast_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	$UI/Root.add_child(toast_layer)
	# A new instance pushed by AppRouter does not go through its suspend/resume: it takes the current camera itself on
	# entering the tree, or the frozen map's camera would stay (2026-09-04 final review C1; farm.gd::_ready() too).
	cam.make_current()
	rig = Avatar.create_rig()
	anchor.add_child(rig)
	rig.config_applied.connect(_on_config_applied)
	rig.busy_changed.connect(_on_rig_busy_changed)
	rig.slot_applied.connect(_on_rig_slot_applied)
	AvatarFxWarmup.start(self, Callable(), true)

	# The thumbnail renderer lives under the scene and goes with it; the catalogue is the rig's, and its parts are posed
	# as they hang on the rig's bones (SEN-C-571).
	var thumbnailer := PartThumbnailer.new()
	thumbnailer.name = "PartThumbnailer"
	thumbnailer.catalog = Avatar.catalog
	thumbnailer.skeleton = rig.skeleton
	add_child(thumbnailer)
	parts_panel.thumbnailer = thumbnailer

	if shop == null: shop = WardrobeShop.new(_net_client())
	parts_panel.shop = shop
	parts_panel.setup(rig)
	_build_coins()
	_build_buy_bar()
	shop.changed.connect(_on_shop_changed)
	parts_panel.part_chosen.connect(_on_part_chosen)
	parts_panel.layout_changed.connect(_reframe)
	parts_panel.selection_started.connect(_hide_feedback)
	parts_panel.selection_failed.connect(_show_feedback.bind(UiBarToast.Kind.WARNING))
	parts_panel.slot_changed.connect(_on_slot_changed)
	back_button.pressed.connect(_on_back)
	restore_button.pressed.connect(_on_restore)
	done_button.pressed.connect(_on_done)
	safe_area.margins_applied.connect(_on_safe_margins_applied)
	get_viewport().size_changed.connect(_reframe)

	_base = Avatar.load_outfit()
	rig.apply_config(_base.duplicate_config())
	# SafeArea's first signal comes before this _ready(): refresh, so the camera keeps clear of the real safe area.
	safe_area.refresh()
	_place_drawer()
	_refresh_completion_state()
	parts_panel.play_enter()
	_load_shop()


## The signed-in client (Net), or null: no shop then.
func _net_client() -> ApiClient:
	var net := get_node_or_null("/root/Net")
	if net == null or not (net.get("client") is ApiClient): return null
	return net.client


## Reads the shop; failed, the amber line with Retry stays until tapped.
func _load_shop() -> void:
	if not shop.can_reach(): return
	var ok: bool = await shop.fetch()
	if not is_inside_tree(): return
	if ok: _follow_saved()
	else: _show_load_failed()


## SEN-C-552: the shop's answer brought the look the server keeps to a phone with none saved (Avatar.take_server_outfit):
## the figure takes it, keeping the slots the player changed meanwhile.
func _follow_saved() -> void:
	var saved := Avatar.load_outfit()
	if rig == null or saved.changed_slots(_base).is_empty(): return
	var draft := rig.desired_config()
	var look := saved.duplicate_config()
	for slot in draft.changed_slots(_base): look.slots[slot] = draft.slots.get(slot, "")
	_base = saved
	rig.apply_config(look)
	parts_panel.refresh()
	_refresh_completion_state()
	_refresh_bar()


## SEN-C-552: a phone with no look saved whose shop could not be read does not know the look the server keeps; a save
## here would put a look started from the default one over it at the next save to the server.
func server_look_unknown() -> bool:
	return shop.can_reach() and shop.state != WardrobeShop.State.READY and not Avatar.has_own_outfit()


func _show_load_failed() -> void:
	var toast := _show_feedback(L10n.text(LOAD_FAILED), UiBarToast.Kind.WARNING, 3600.0)
	toast.name = "ShopLoadFailed"
	toast.set_meta(&"_sticky", true)
	var retry := Button.new()
	retry.name = "Retry"
	retry.text = L10n.text("Retry")
	retry.focus_mode = Control.FOCUS_NONE
	retry.theme_type_variation = UiTokens.BUTTON_CMD_SECONDARY
	retry.custom_minimum_size = Vector2(64, 32)
	retry.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	retry.pressed.connect(func():
		toast.dismiss()
		_load_shop())
	toast.label.get_parent().add_child(retry)
	toast.label.autowrap_mode = TextServer.AUTOWRAP_OFF
	(func():
		if not is_instance_valid(toast): return
		toast.reset_size()
		toast.position.x = roundf((toast_layer.size.x - toast.size.x) * 0.5)).call_deferred()


## The shop was read after all (Done read it again): its `Couldn't load` line goes.
func _dismiss_load_failed() -> void:
	if not is_inside_tree(): return
	for t in feedback_toasts():
		if t.has_meta(&"_sticky"): (t as UiBarToast).dismiss()


## The coins capsule (the HUD's glass one) under Done, and the red edge it flashes when the coins fall short.
func _build_coins() -> void:
	coins_pill = UiGlassCapsule.coins(UiArt.COIN)
	coins_pill.name = "Coins"
	coins_pill.visible = false
	$UI/Root.add_child(coins_pill)
	_coins_flash = Panel.new()
	_coins_flash.name = "Flash"
	_coins_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_coins_flash.add_theme_stylebox_override(&"panel", UiStyleBox.make(Color.TRANSPARENT, 14.0, UiTokens.COLOR_ACTION_DANGER, 2.0))
	_coins_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_coins_flash.offset_left = -2.0
	_coins_flash.offset_top = -2.0
	_coins_flash.offset_right = 2.0
	_coins_flash.offset_bottom = 2.0
	_coins_flash.modulate.a = 0.0
	coins_pill.add_child(_coins_flash)
	coins_pill.resized.connect(_place_coins)


## Out of the tree (Done has popped the room; a deferred call or a resize may still come) nothing is placed: the room
## has no viewport then, and the release build would read through a null one (SEN-C-508 W-1782: SIGSEGV after Done).
func _place_coins() -> void:
	if coins_pill == null or not is_inside_tree(): return
	var top := _safe_margins.y + UiTokens.SIZE_SCREEN_SAFE_INSET + UiTokens.SIZE_TOUCH_MIN + COINS_GAP
	var w := _view_size().x
	coins_pill.size = coins_pill.get_combined_minimum_size()
	coins_pill.position = Vector2(w - _safe_margins.z - UiTokens.SIZE_SCREEN_EDGE - coins_pill.size.x, top)


func _on_shop_changed() -> void:
	if not is_inside_tree(): return
	var state: int = shop.state
	coins_pill.visible = state == WardrobeShop.State.LOADING or shop.has_parcel()
	if state == WardrobeShop.State.LOADING:
		coins_pill.text = BUSY_TEXT
	elif shop.has_parcel() and shop.coins != _coins_shown:
		if _coins_shown < 0 or coins_pill.text == BUSY_TEXT: _coins_shown = shop.coins
		_roll_coins(shop.coins)
	_place_coins.call_deferred()
	_refresh_bar()


## M-07: the coins roll from what they showed to the server's number (400).
func _roll_coins(to: int) -> void:
	var from := _coins_shown if _coins_shown >= 0 else to
	_coins_shown = to
	if UiMotion.reduced or from == to:
		coins_pill.text = str(to)
		return
	var tw := UiMotion.tween(coins_pill, UiTokens.MOTION_EASING_STANDARD)
	tw.tween_method(func(v: float): coins_pill.text = str(roundi(v)), float(from), float(to), UiMotion.secs(UiTokens.MOTION_DURATION_SLOW_MS))


## A-4 ⑨: short of coins: the capsule edges red and shakes once; the edge fades after 600.
func _flash_coins() -> void:
	if coins_pill == null or not coins_pill.visible: return
	_coins_flash.modulate.a = 1.0
	var tw := UiMotion.tween(_coins_flash, UiTokens.MOTION_EASING_EXIT)
	tw.tween_interval(0.6)
	tw.tween_property(_coins_flash, "modulate:a", 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_QUICK_MS))
	_shake(coins_pill)


## A-2: the buy bar over the sheet, the part's thumbnail, name, `✦ Effect`, price and Buy.
func _build_buy_bar() -> void:
	buy_bar = _BuyBar.new()
	buy_bar.name = "BuyBar"
	buy_bar.visible = false
	(buy_bar as _BuyBar).buy_button.pressed.connect(func(): if bar_part != "": _ask_buy(bar_part))
	$UI/Root.add_child(buy_bar)
	$UI/Root.move_child(buy_bar, drawer.get_index())   # under the sheet: the hanger stands over the bar


func _place_bar() -> void:
	if buy_bar == null or drawer == null or not is_inside_tree(): return
	var w := _view_size().x
	var bottom := _view_size().y - (sheet_height() + _safe_margins.w) - BAR_GAP
	buy_bar.size = Vector2(w - UiTokens.SIZE_SCREEN_EDGE * 2.0, BAR_H)
	buy_bar.position = Vector2(UiTokens.SIZE_SCREEN_EDGE, bottom - BAR_H)


## A part was tapped: one on sale and not owned brings the bar (the figure turns for a back accessory, free to try).
func _on_part_chosen(slot: StringName, part_id: String) -> void:
	if part_id != "" and shop.on_sale(part_id):
		bar_part = part_id
		_bar_slot = slot
	elif slot == _bar_slot or (part_id == "" and bar_part != "" and String(rig.desired_part(_bar_slot)) != bar_part):
		bar_part = ""
		_bar_slot = &""
	_refresh_bar()
	if slot in BACK_SLOTS and part_id != "":
		_turn_to(BACK_TURN_DEG)
		# A-2 shows the whole figure wearing the bag (V-1819 ②): the close torso framing would let it fill the preview.
		if cam.focus_region != DressingCamera.Region.FULL:
			cam.focus_region = DressingCamera.Region.FULL
			_reframe(true)


## The bar shows while its part is still worn and still on sale; else it goes.
func _refresh_bar() -> void:
	if buy_bar == null or not is_inside_tree(): return
	if bar_part != "" and (not shop.on_sale(bar_part) or String(rig.desired_part(_bar_slot)) != bar_part):
		bar_part = ""
		_bar_slot = &""
	if _bar_room != (bar_part != ""):
		_bar_room = bar_part != ""
		_reframe(true)
	var bar := buy_bar as _BuyBar
	if bar_part == "":
		bar.hide_bar()
		return
	var price: int = shop.price(bar_part)
	bar.show_part(PartsPanel.part_label(_bar_slot, bar_part), price, WardrobeShop.is_effect(bar_part),
		shop.coins >= 0 and shop.coins < price)
	_place_bar()
	var part := bar_part
	var tex: Texture2D = await parts_panel.thumbnailer.thumbnail(part) if parts_panel.thumbnailer != null and Avatar.loader.is_available(part) else null
	if is_instance_valid(bar) and bar_part == part and tex != null: bar.set_thumb(tex)


func _turn_to(deg: float) -> void:
	if _turn_tween != null and _turn_tween.is_valid(): _turn_tween.kill()
	var target := anchor.rotation.y + wrapf(deg_to_rad(deg) - anchor.rotation.y, -PI, PI)
	if UiMotion.reduced:
		anchor.rotation.y = target
		return
	_turn_tween = UiMotion.tween(anchor, UiTokens.MOTION_EASING_STANDARD)
	_turn_tween.tween_property(anchor, "rotation:y", target, UiMotion.secs(UiTokens.MOTION_DURATION_EMPHASIS_MS))


## A-3 / A-4: buy one part.
func _ask_buy(part: String) -> void:
	if _committing or is_instance_valid(shop_dialog) or not shop.on_sale(part): return
	var price: int = shop.price(part)
	var name_ := PartsPanel.part_label(Avatar.catalog.part(part).slot, part)
	var d := _open_dialog({title = L10n.format_text("Buy %s?", name_), thumb = true, effect = WardrobeShop.is_effect(part),
		balance = [shop.coins, shop.coins - price], primary = L10n.format_text("Buy · %d", price), primary_coin = true})
	if shop.coins < price:
		d.set_short(price - shop.coins)
		_flash_coins()
	d.primary.connect(_buy.bind(part))
	d.stay.connect(_close_dialog)
	if parts_panel.thumbnailer != null and Avatar.loader.is_available(part):
		var tex: Texture2D = await parts_panel.thumbnailer.thumbnail(part)
		if is_instance_valid(d): d.set_thumb(tex)


func _buy(part: String) -> void:
	var d := shop_dialog
	if not is_instance_valid(d) or shop.busy: return
	var name_ := PartsPanel.part_label(Avatar.catalog.part(part).slot, part)
	d.set_busy(true)
	parts_panel.set_interaction_enabled(false)
	var r: Dictionary = await shop.buy(part)
	if not is_inside_tree(): return
	parts_panel.set_interaction_enabled(not _committing)
	if buy_bar != null: (buy_bar as _BuyBar).buy_button.disabled = _committing
	if is_instance_valid(d): d.set_busy(false)
	if r.ok or r.code == "PART_OWNED":
		_close_dialog()
		_hide_feedback()
		_roll_coins(shop.coins)
		parts_panel.mark_bought(part)
		_refresh_bar()
		_show_feedback(L10n.format_text(BOUGHT, name_), UiBarToast.Kind.SUCCESS)
		return
	_roll_coins(shop.coins)
	if r.code == "NOT_ENOUGH_COINS":
		if is_instance_valid(d): d.set_short(_need(r, shop.price(part)))
		_flash_coins()
		return
	_show_feedback(L10n.text(BUY_FAILED), UiBarToast.Kind.ERROR)
	if r.code == "NOT_FOR_SALE":
		_close_dialog()
		shop.fetch()


## How many more coins a refusal says are needed (detail {coins, need}), else from the price.
func _need(r: Dictionary, price: int) -> int:
	var detail: Dictionary = r.get("detail", {})
	if (detail.get("need") is float or detail.get("need") is int) and (detail.get("coins") is float or detail.get("coins") is int):
		return maxi(1, int(detail.need) - int(detail.coins))
	return maxi(1, price - maxi(shop.coins, 0))


func _open_dialog(spec: Dictionary) -> Control:
	_close_dialog()
	shop_dialog = ShopDialog.new(spec)
	shop_dialog.theme = UiKit.theme()
	$UI/Root.add_child(shop_dialog)
	$UI/Root.move_child(shop_dialog, toast_layer.get_index())   # toasts stay over it
	shop_dialog.open()
	return shop_dialog


func _close_dialog() -> void:
	if is_instance_valid(shop_dialog): shop_dialog.close()
	shop_dialog = null


## The worn parts the player does not own ([{slot, id}]): a part on sale tried on, a tester's part.
func unowned_parts(config: AvatarConfig) -> Array:
	var out: Array = []
	for slot in Avatar.slot_table.slot_names():
		var id := String(config.slots.get(slot, ""))
		if id != "" and not shop.owns(id): out.append({slot = slot, id = id})
	return out


## Rows, total and the parts to buy for the A-7 / A-8 questions.
func _purchase_of(unowned: Array) -> Dictionary:
	var rows: Array = []
	var buys: Array = []
	var total := 0
	for p in unowned:
		var price: int = shop.price(p.id) if shop.on_sale(p.id) else 0
		if price > 0:
			buys.append(p.id)
			total += price
		rows.append({name = PartsPanel.part_label(p.slot, p.id), price = price, effect = WardrobeShop.is_effect(p.id), part = p.id})
	return {rows = rows, buys = buys, total = total}


## A-7 (Done) or A-8 (leaving): buy the parts worn and not owned and save, or (A-7) save without them / (A-8) discard.
func _ask_buy_and_save(unowned: Array, leaving := false) -> void:
	var plan := _purchase_of(unowned)
	var spec := {title = L10n.text("Save your new look?" if leaving else "Buy and save?"), rows = plan.rows}
	if plan.buys.is_empty():
		spec.primary = L10n.text("Save without them")
	else:
		spec.balance = [shop.coins, shop.coins - plan.total]
		spec.primary = L10n.format_text("Buy & save · %d", plan.total)
		spec.primary_coin = true
		spec.secondary = L10n.text("Discard") if leaving else L10n.text("Save without them")
		spec.secondary_danger = leaving
	var d := _open_dialog(spec)
	if not plan.buys.is_empty() and shop.coins < plan.total:
		d.set_short(plan.total - shop.coins)
		_flash_coins()
	d.stay.connect(_close_dialog)
	if plan.buys.is_empty():
		d.primary.connect(_save_without.bind(unowned))
	else:
		d.primary.connect(_buy_and_save.bind(plan.buys, unowned))
		if leaving:
			d.secondary.connect(func():
				_close_dialog()
				AppRouter.pop_instance())
		else:
			d.secondary.connect(_save_without.bind(unowned))
	for p in unowned:
		if parts_panel.thumbnailer == null or not Avatar.loader.is_available(p.id): continue
		var tex: Texture2D = await parts_panel.thumbnailer.thumbnail(p.id)
		if is_instance_valid(d): d.set_row_thumb(p.id, tex)


## Buy & save: the parts not on sale (a tester's) come off first; then one batch buys and saves.
func _buy_and_save(buys: Array, unowned: Array) -> void:
	var d := shop_dialog
	if _committing or shop.busy: return
	if is_instance_valid(d): d.set_busy(true)
	var off := unowned.filter(func(p): return not p.id in buys)
	await _take_off(off)
	if not is_inside_tree(): return
	var ok := await _commit(true, buys)
	if ok or not is_inside_tree(): return
	if is_instance_valid(d): d.set_busy(false)


## Save without them: each slot worn with a part not owned goes back to the part last saved there (SEN-C-502 A-7 ⑭;
## V-1819), then Done's save.
func _save_without(unowned: Array) -> void:
	if _committing: return
	_close_dialog()
	await _take_off(unowned)
	if not is_inside_tree(): return
	await _commit(false, [])


func _take_off(parts: Array) -> void:
	var saved := Avatar.load_outfit()
	for p in parts:
		var back := saved_part_for(saved, p.slot)
		if back.is_empty(): rig.unequip(p.slot)
		else: rig.equip(p.slot, back)
	parts_panel.refresh()
	await _wait_idle()


## What a slot goes back to when its part not owned comes off: the part last saved there, if the player owns it (a
## saved part always is, but a tester's outfit is worn over the save); else the slot's default part, or empty.
func saved_part_for(saved: AvatarConfig, slot: StringName) -> String:
	var id := String(saved.slots.get(slot, ""))
	if not id.is_empty() and shop.owns(id): return id
	var def := Avatar.slot_table.slot(slot)
	return def.default_part if def != null and def.required else ""


func _wait_idle() -> void:
	await get_tree().process_frame
	while is_instance_valid(rig) and rig.is_busy():
		await rig.busy_changed
		if not is_inside_tree(): return


## A full-screen root under the UI layer for the sheet and the toasts (themed with the v3 kit).
func _ui_root() -> Control:
	var root := Control.new()
	root.name = "Root"
	root.theme = UiKit.theme()
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	return root


func _build_top_bar() -> void:
	top_bar.theme = UiKit.theme()
	back_button = UiGlassButton.new(null, UiGlassButton.Glyph.BACK)
	back_button.name = "BackButton"
	back_button.tooltip_text = L10n.text("Back")
	top_bar.add_child(back_button)
	title_tag = UiTagPill.new("Dressing")
	title_tag.name = "Title"
	title_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top_bar.add_child(title_tag)
	var spacer := Control.new()
	spacer.name = "Spacer"
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(spacer)
	restore_button = UiGlassButton.new(RESET_ICON)
	restore_button.name = "RestoreButton"
	restore_button.tooltip_text = L10n.text("Reset")
	top_bar.add_child(restore_button)
	done_button = Button.new()
	done_button.name = "DoneButton"
	done_button.focus_mode = Control.FOCUS_NONE
	done_button.theme_type_variation = UiTokens.BUTTON_CMD_PRIMARY
	done_button.text = L10n.text("Done")
	done_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	done_button.custom_minimum_size = Vector2(DONE_MIN_W, UiTokens.SIZE_TOUCH_MIN)
	UiMotion.press_feedback(done_button)
	top_bar.add_child(done_button)


func _on_config_applied(_config: AvatarConfig) -> void:
	_initial_ready = true
	var animation_player := rig.get_node_or_null("AnimationPlayer") as AnimationPlayer
	if animation_player:
		animation_player.play("idle")
	parts_panel.refresh()
	_refresh_completion_state()
	_reframe()


## Changing clothes never reframes: the camera frames DressingCamera.reference_box(), a box that does not depend on
## the outfit, so a tall hairdo does not push it back (save an outfit on sale under the buy bar, whose hem the top
## framing reaches down to, SEN-C-634). Layout changes (safe area, sheet, viewport) still reframe; a slot
## switch zooms on its part. Zooming out: entering (FULL), a tap on the figure, the same tab again.
func _on_slot_changed(slot: StringName) -> void:
	if not slot in BACK_SLOTS and absf(wrapf(anchor.rotation.y, -PI, PI)) > 0.01 and _turn_tween != null: _turn_to(0.0)
	_slot_region = DressingCamera.region_for_slot(slot)
	cam.focus_region = _slot_region
	_reframe(true)


func _toggle_focus() -> void:
	var full: int = DressingCamera.Region.FULL
	cam.focus_region = full if cam.focus_region != full else _slot_region
	_reframe(true)


## SEN-C-634: the outfit under the bar arrives after the bar (it loads, or another outfit on sale replaces it with the
## bar still up): the top framing follows its hem. Other changes of clothes leave the camera alone.
func _on_rig_slot_applied(slot: StringName, _part_id: String) -> void:
	if slot == &"cloth" and is_instance_valid(cam) and _outfit_floor() != cam.outfit_floor: _reframe(true)


func _on_rig_busy_changed(_busy: bool) -> void:
	_refresh_completion_state()


## The bar sits 8 under the safe top and 12 from the sides (the glass ‹ draws its 36 disc 4 inside its 44 hit area).
func _on_safe_margins_applied(margins: Vector4) -> void:
	_safe_margins = margins
	var inset := (UiTokens.SIZE_TOUCH_MIN - UiTokens.SIZE_HUD_SIDE_BUTTON) * 0.5
	safe_area.add_theme_constant_override(&"margin_left", roundi(margins.x + UiTokens.SIZE_SCREEN_EDGE - inset))
	safe_area.add_theme_constant_override(&"margin_top", roundi(margins.y + UiTokens.SIZE_SCREEN_SAFE_INSET))
	safe_area.add_theme_constant_override(&"margin_right", roundi(margins.z + UiTokens.SIZE_SCREEN_EDGE))
	_place_drawer()
	_reframe()


## Unsaved changes: the outfit wanted now differs from the saved one (a part still loading counts).
func has_changes() -> bool:
	if rig == null: return false
	return not rig.desired_config().changed_slots(Avatar.load_outfit()).is_empty()


func _on_back() -> void:
	if _committing:
		return
	if is_instance_valid(leave_confirm) or is_instance_valid(shop_dialog):
		return
	if has_changes():
		_ask_before_leaving()
		return
	# The rig is a draft: leaving without save() drops it.
	AppRouter.pop_instance()


## Android Back: the confirm's ✕ while it is up, else ‹. The room handles it either way (AppRouter: locked).
func is_back_navigation_locked() -> bool:
	if _committing:
		return true
	if is_instance_valid(leave_confirm) and not leave_confirm.closing:
		_close_confirm()
		return true
	if is_instance_valid(shop_dialog):
		if not shop_dialog.busy: _close_dialog()
		return true
	if has_changes():
		_ask_before_leaving()
		return true
	return false


func _ask_before_leaving() -> void:
	if is_instance_valid(leave_confirm) and not leave_confirm.closing: return
	if is_instance_valid(shop_dialog): return
	# A-8: parts on sale tried on and not bought: the question lists them, Buy & save · price / Discard.
	var unowned := unowned_parts(rig.desired_config())
	if unowned.any(func(p): return shop.on_sale(p.id)):
		_ask_buy_and_save(unowned, true)
		return
	leave_confirm = LeaveConfirm.new()
	leave_confirm.theme = UiKit.theme()
	$UI/Root.add_child(leave_confirm)
	leave_confirm.save.connect(func():
		_close_confirm()
		_on_done())
	leave_confirm.discard.connect(func():
		_close_confirm()
		AppRouter.pop_instance())
	leave_confirm.stay.connect(_close_confirm)
	leave_confirm.open()


func _close_confirm() -> void:
	if is_instance_valid(leave_confirm): leave_confirm.close()
	leave_confirm = null


func _on_restore() -> void:
	if _committing:
		return
	_hide_feedback()
	rig.apply_config(Avatar.slot_table.default_config())
	parts_panel.refresh()
	_refresh_completion_state()
	_refresh_bar()


func _on_done() -> void:
	if _committing or rig == null:
		return
	_committing = true
	_refresh_completion_state()
	# Guard the race in code as well: a test or a key may fire before the button is disabled; wait for the assembly.
	while rig.is_busy():
		await rig.busy_changed
		if not is_inside_tree() or not is_instance_valid(rig):
			return
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(rig):
		return
	# The shop still being read: its answer says whether the server keeps the outfit and what the player owns.
	while shop.state == WardrobeShop.State.LOADING:
		await shop.changed
		if not is_inside_tree(): return
	# The shop could not be read (offline when the room opened, SEN-C-567): read again, it says whether the server keeps
	# the outfit (and, to a phone with none saved, the look it keeps: SEN-C-552); still unread, _commit saves nothing.
	if shop.state == WardrobeShop.State.FAILED:
		var read: bool = await shop.fetch()
		if not is_inside_tree(): return
		if read:
			_dismiss_load_failed()
			_follow_saved()
			await _wait_idle()
			if not is_inside_tree(): return
	var unowned := unowned_parts(outfit_to_save())
	if not unowned.is_empty():
		_committing = false
		_refresh_completion_state()
		_ask_buy_and_save(unowned)
		return
	await _commit(false, [])


## What Done saves: the outfit on the figure, with a part still waiting for its pack (SEN-C-427: its slot wears the
## stand-in meanwhile) saved as itself — the player chose it, and it goes on once the pack comes.
func outfit_to_save() -> AvatarConfig:
	var config := rig.current_config()
	var waiting := rig.waiting_parts()
	for slot in waiting: config.slots[slot] = waiting[slot]
	return config


## The save: with a parcel the server first (buying `buys` in the same batch), here only after its yes; without one,
## here only, as before. True when saved (the room is leaving).
func _commit(buying: bool, buys: Array) -> bool:
	_committing = true
	_refresh_completion_state()
	await _wait_idle()
	if not is_inside_tree(): return false
	var config := outfit_to_save()
	# With the shop unread the server may keep the outfit: saved here alone, the two would differ (SEN-C-567). Nothing
	# is saved, as when the server's save gets no answer.
	if shop.state == WardrobeShop.State.FAILED:
		_committing = false
		_refresh_completion_state()
		_show_feedback(L10n.text(SAVE_FAILED), UiBarToast.Kind.ERROR)
		_shake(done_button)
		return false
	if shop.has_parcel():
		var r: Dictionary = await shop.save(config, buys)
		if not is_inside_tree(): return false
		if not r.ok:
			_committing = false
			_refresh_completion_state()
			if buying: _roll_coins(shop.coins)
			var unowned := unowned_parts(config)
			if r.code == "PART_NOT_OWNED" and not unowned.is_empty():
				_ask_buy_and_save(unowned)
			elif r.code == "PART_OWNED":
				# A Buy & save whose answer was lost had gone through: the server's list (taken from this refusal) has
				# the parts now; save with what is still not owned asked about again, or straight away.
				_close_dialog()
				if unowned.is_empty(): return await _commit(false, [])
				_ask_buy_and_save(unowned)
			elif r.code == "NOT_ENOUGH_COINS" and is_instance_valid(shop_dialog):
				var plan := _purchase_of(unowned_parts(config))
				shop_dialog.set_short(_need(r, plan.total))
				_flash_coins()
			else:
				_show_feedback(L10n.text(BUY_FAILED if buying else SAVE_FAILED), UiBarToast.Kind.ERROR)
				if not is_instance_valid(shop_dialog): _shake(done_button)
			return false
	elif server_look_unknown():
		_committing = false
		_show_feedback(L10n.text(SAVE_FAILED), UiBarToast.Kind.ERROR)
		_shake(done_button)
		_refresh_completion_state()
		return false
	var error := Avatar.save_outfit(config)
	if error != OK:
		_committing = false
		push_warning("DressingRoom: save failed with error %d" % error)
		_show_feedback(L10n.text(SAVE_FAILED), UiBarToast.Kind.ERROR)
		_shake(done_button)
		_refresh_completion_state()
		return false
	_close_dialog()
	AppRouter.pop_instance()
	return true


func _refresh_completion_state() -> void:
	if rig == null:
		return
	var busy := rig.is_busy()
	done_button.disabled = _committing or busy
	back_button.disabled = _committing
	restore_button.disabled = _committing
	parts_panel.set_interaction_enabled(not _committing)
	if buy_bar != null: (buy_bar as _BuyBar).buy_button.disabled = _committing
	# Busy (loading, trying a part on, saving): three dots at the same width (②-B).
	done_button.text = BUSY_TEXT if _committing or busy else L10n.text("Done")


## A toast under the top bar; one already up stays and the new one goes under it.
func _show_feedback(message: String, kind := UiBarToast.Kind.ERROR, hold_s := TOAST_HOLD_S) -> UiBarToast:
	var top := _safe_margins.y + UiTokens.SIZE_SCREEN_SAFE_INSET + UiTokens.SIZE_TOUCH_MIN + TOAST_GAP
	# Under the coins capsule when it shows (SEN-C-502 A-5 / A-6).
	if coins_pill != null and coins_pill.visible:
		top = maxf(top, coins_pill.position.y + coins_pill.size.y + UiTokens.SPACE_S4)
	for t in toast_layer.get_children():
		if t is UiBarToast and not t.has_meta(&"_leaving"):
			top = maxf(top, (t as UiBarToast).rest_y() + t.size.y + UiTokens.SPACE_S4)
	var toast := UiBarToast.new(message, kind)
	return toast.pop(toast_layer, top, hold_s)


func feedback_toasts() -> Array:
	return toast_layer.get_children().filter(func(t): return t is UiBarToast and not t.has_meta(&"_leaving"))


## A new choice clears them, but not the shop's `Couldn't load` line (it stays until tapped or retried).
func _hide_feedback() -> void:
	for t in feedback_toasts():
		if not t.has_meta(&"_sticky"): (t as UiBarToast).dismiss()


## M-02: ±4 along x three times over 200 (linear).
func _shake(c: Control) -> void:
	if UiMotion.reduced or not c.is_inside_tree(): return
	var rest := c.position.x
	var tw := UiMotion.tween(c, UiTokens.MOTION_EASING_LINEAR)
	var step := UiMotion.secs(UiTokens.MOTION_DURATION_BASE_MS) / 6.0
	for i in 3:
		tw.tween_property(c, "position:x", rest + SHAKE_PX, step)
		tw.tween_property(c, "position:x", rest - SHAKE_PX, step)
	tw.tween_property(c, "position:x", rest, 0.0)


func _unhandled_input(event: InputEvent) -> void:
	# The press's start and the distance travelled tell a tap on the figure (framing) from a drag (turning): a release
	# within TAP_SLOP is a tap. Touch and mouse both: phones send ScreenTouch/ScreenDrag, desktop MouseButton/Motion.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_on_press_changed(event.pressed, event.position)
	elif event is InputEventScreenTouch:
		_on_press_changed(event.pressed, event.position)
	elif event is InputEventMouseMotion and _dragging:
		_track_drag(event.relative)
	elif event is InputEventScreenDrag:
		_track_drag(event.relative)


func _on_press_changed(pressed: bool, _at: Vector2) -> void:
	if pressed:
		_dragging = true
		_drag_distance = 0.0
		return
	var was_tap := _dragging and _drag_distance <= TAP_SLOP
	_dragging = false
	if was_tap:
		_toggle_focus()


## The path's length, not the straight distance: turning out and back again ends where it began, but it was a drag.
func _track_drag(relative: Vector2) -> void:
	anchor.rotate_y(-relative.x * 0.01)
	_drag_distance += relative.length()


## A tab with its sub-category row stands at SHEET_MAX (SEN-C-502 c).
func sheet_height() -> float:
	var vh := _view_size().y
	if parts_panel != null and parts_panel.wants_tall(): return SHEET_MAX
	return clampf(vh * SHEET_RATIO, SHEET_MIN, SHEET_MAX)


func _place_drawer() -> void:
	if drawer == null: return
	var h := sheet_height() + _safe_margins.w
	drawer.offset_top = -h
	drawer.offset_bottom = 0.0
	drawer.offset_left = 0.0
	drawer.offset_right = 0.0
	_place_bar()
	_place_coins()


## The visible size, or the design's 360 × 640 while the room is out of the tree (no viewport then).
func _view_size() -> Vector2:
	var vp := get_viewport() if is_inside_tree() else null
	return vp.get_visible_rect().size if vp != null else Vector2(360, 640)


func _reframe(animate := false) -> void:
	if not is_inside_tree(): return
	var compact := _view_size().y < 720.0
	parts_panel.set_compact(compact)
	_place_drawer()
	# Requests in one frame are merged into the next; if any asks for a tween, it tweens (a slot switch and the safe
	# area's callback may land in the same frame, and a hard cut would eat the push-in).
	_reframe_animated = _reframe_animated or animate
	if _reframe_queued:
		return
	_reframe_queued = true
	await get_tree().process_frame
	_reframe_queued = false
	var animated := _reframe_animated
	_reframe_animated = false
	if not is_instance_valid(rig) or not is_instance_valid(cam) or not is_inside_tree():
		return
	# Canvas background stays fixed when category focus moves the 3D camera.
	room_background.size = _view_size()
	var header_bottom := _safe_margins.y + UiTokens.SIZE_SCREEN_SAFE_INSET + UiTokens.SIZE_TOUCH_MIN + 8.0
	cam.safe_margin_top = header_bottom
	cam.safe_margin_bottom = 0.0
	cam.drawer_height = sheet_height() + _safe_margins.w + (BAR_GAP + BAR_H if _bar_room else 0.0)
	cam.clear_of_bar = _bar_room
	cam.outfit_floor = _outfit_floor()
	cam.reframe(rig, _view_size(), animated)


## SEN-C-634: the hem of the outfit under the buy bar, once the rig draws it (DressingCamera.outfit_floor); INF for none.
func _outfit_floor() -> float:
	if not _bar_room or _bar_slot != &"cloth": return INF
	return DressingCamera.outfit_floor_of(rig, &"cloth", bar_part)


## A-2's buy bar: a white card (radius 16, e2) over the sheet: the part's thumbnail in a Ø40 circle, its name (14
## ExtraBold) with `✦ Effect`, the coin and price under it (deep orange when short), and Buy (the primary pill, 88 by
## 44) at the right. In: y +12 → 0 and fades in over 200 (ease out); out: fades over 160.
class _BuyBar extends PanelContainer:
	var thumb: Control
	var name_label: Label
	var price_label: Label
	var effect_tag: Control
	var buy_button: Button
	var _shown := false
	var _tween: Tween

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		var box := StyleBoxFlat.new()
		box.bg_color = Color.WHITE
		box.set_corner_radius_all(16)
		box.shadow_color = UiTokens.ELEVATION_E2_COLOR
		box.shadow_size = 12
		box.shadow_offset = Vector2(0, 6)
		box.content_margin_left = 10
		box.content_margin_right = 8
		box.content_margin_top = 8
		box.content_margin_bottom = 8
		box.anti_aliasing = true
		add_theme_stylebox_override(&"panel", box)
		var h := HBoxContainer.new()
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_theme_constant_override(&"separation", UiTokens.SPACE_S5)
		add_child(h)
		thumb = ShopDialog._Circle.new(40.0)
		thumb.name = "Thumb"
		thumb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(thumb)
		var col := VBoxContainer.new()
		col.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.alignment = BoxContainer.ALIGNMENT_CENTER
		col.add_theme_constant_override(&"separation", 0)
		h.add_child(col)
		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_theme_constant_override(&"separation", UiTokens.SPACE_S3)
		col.add_child(top)
		name_label = UiKit.label("", UiTokens.STYLE_C14_XB, UiTokens.COLOR_TEXT_PRIMARY)
		name_label.name = "Name"
		top.add_child(name_label)
		effect_tag = ShopDialog.effect_pill()
		effect_tag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		top.add_child(effect_tag)
		var price_row := HBoxContainer.new()
		price_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		price_row.add_theme_constant_override(&"separation", UiTokens.SPACE_S2)
		col.add_child(price_row)
		var coin := UiKit.icon(UiArt.COIN, 14.0)
		coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		price_row.add_child(coin)
		price_label = UiKit.label("", UiTokens.STYLE_C13_XB, UiTokens.COLOR_TEXT_PRIMARY)
		price_label.name = "Price"
		price_row.add_child(price_label)
		buy_button = Button.new()
		buy_button.name = "Buy"
		buy_button.text = L10n.text("Buy")
		buy_button.focus_mode = Control.FOCUS_NONE
		buy_button.theme_type_variation = UiTokens.BUTTON_CMD_PRIMARY
		buy_button.custom_minimum_size = Vector2(88, UiTokens.SIZE_TOUCH_MIN)
		buy_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		UiMotion.press_feedback(buy_button)
		h.add_child(buy_button)

	func show_part(name_: String, price: int, effect: bool, short: bool) -> void:
		var changed := name_label.text != name_
		name_label.text = name_
		price_label.text = str(price)
		price_label.add_theme_color_override(&"font_color", PartsPanel.SHORT_INK if short else (UiTokens.COLOR_GOLD_INK if effect else UiTokens.COLOR_TEXT_PRIMARY))
		effect_tag.visible = effect
		if changed: (thumb as ShopDialog._Circle).texture = null
		if _shown: return
		_shown = true
		visible = true
		if _tween != null and _tween.is_valid(): _tween.kill()
		if UiMotion.reduced or not is_inside_tree():
			modulate.a = 1.0
			return
		modulate.a = 0.0
		var rest := position.y
		position.y = rest + 12.0
		_tween = UiMotion.tween(self, UiTokens.MOTION_EASING_STANDARD)
		_tween.tween_property(self, "position:y", rest, UiMotion.secs(UiTokens.MOTION_DURATION_BASE_MS))
		_tween.parallel().tween_property(self, "modulate:a", 1.0, UiMotion.secs(UiTokens.MOTION_DURATION_BASE_MS))

	func set_thumb(tex: Texture2D) -> void:
		(thumb as ShopDialog._Circle).texture = tex

	func shown() -> bool: return _shown

	func hide_bar() -> void:
		if not _shown: return
		_shown = false
		if _tween != null and _tween.is_valid(): _tween.kill()
		if UiMotion.reduced or not is_inside_tree():
			visible = false
			return
		_tween = UiMotion.tween(self, UiTokens.MOTION_EASING_EXIT)
		_tween.tween_property(self, "modulate:a", 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_QUICK_MS))
		_tween.tween_callback(func(): if not _shown: visible = false)
