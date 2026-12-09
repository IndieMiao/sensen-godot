extends UiDrawer
## Scott's Animals sheet (SEN-C-601; design SEN-C-599 D-1624, owner SEN-Q-959; the owner's need SEN-C-592#3), opened from
## his greeting's `Animals` key. Built from the kitchen upgrades sheet's pieces (kitchen_upgrades.gd): `Animals` over one
## card per animal, always the three in this order — Chicken, Cow, Sheep (owner SEN-C-592 q5: a house not built still
## shows its row, its key saying so):
## - built: the animal's picture, its name and `2/6` (now / most), the next one's price as NEED-TILE S (LOCK-10: the feed
##   `Carrot 12/5`, then `Coins 640/150`, have/need) and one key, `Buy` or the first gap in the server's order
##   (SEN-C-599#19, the server's buy_animal): `Coop needed` → `Coop full` (no tiles then) → `Need 3 more Carrot` →
##   `Need 120 more coins`. A grey key shakes and the first short tile flashes, no toast (the kitchen sheet's M-02).
## - not built: the picture greyed, the name only, the key `Coop needed` / `Barn needed` / `Sheep Pen needed`.
## Close at the foot. Every number is the rules' and the save's (livestock.buy, SEN-Q-957); the client works nothing out
## of its own. The key only reports (`buy_requested`); the town sends `buy_animal`. While one is out (`hold`) every Buy
## is still (SEN-C-599#45 ①), the pressed one showing three dots; the answer refreshes the whole sheet.
## Copy as PM finalised it on SEN-C-599#19 (C-45), the sheep's feed `Wild Herb` (SEN-C-599#40).

signal buy_requested(building: int)

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const Upgrade = preload("res://scenes/dynamic_farm/parcel_upgrade.gd")
## The rows, in the sheet's order: the livestock building type and its animal's name.
const ROWS := [{"type": "coop", "name": "Chicken"}, {"type": "barn", "name": "Cow"}, {"type": "sheep_pen", "name": "Sheep"}]
## Player-visible words, as PM finalised them on SEN-C-599#19 (C-45), in English; say() gives the game's language.
const COPY := {"title": "Animals", "key": "Animals", "buy": "Buy", "count": "%d/%d", "needed": "%s needed", "full": "%s full",
	"short": "Need %d more %s", "coins": "Need %d more coins", "coins_tile": "Coins", "added": "%s added",
	"failed": "Couldn't buy. Try again."}
## SEN-C-655: the Journey table's (assets/localization/zh_CN.json) entries for this sheet carry `@animals`, so `Buy`,
## `Coins`, `Cow` … read in Chinese here and nowhere else. A whole line is one entry (`Coop needed`, `Need %d more
## Carrot`, `Chicken added`): Chinese orders its words its own way. They follow the sheet's own auto-translation, as
## every other label on it does (C-655#39; LOCK-23's English default, C-144): the dynamic farm's root switches it off,
## so there the sheet is English like the rest of the page (its Close, Scott's other keys); only a UI that really
## translates reads PM's final Chinese (C-655#7). English: every line exactly as COPY makes it.
const CONTEXT := "animals"
## Refusals that say the save is not what the sheet showed (SEN-C-599#45 ②): no toast, the row's grey key says it.
const CONDITION_CODES := ["NO_BUILDING", "NOT_LIVESTOCK", "NOT_FOR_SALE", "ANIMAL_LIMIT", "NOT_ENOUGH", "NOT_ENOUGH_COINS"]
const HEIGHT := 560.0
const ICON := 40.0
const KEY_H := 34.0
const CARD_GAP := 10
const CARD_RADIUS := 12.0
const CARD_PAD := 12.0
## A row whose house is not built: its picture greyed and faded (the design's 55 %).
const DIM_ALPHA := 0.55
const _GREY := "shader_type canvas_item;\nvoid fragment() {\n\tvec4 c = texture(TEXTURE, UV) * COLOR;\n\tc.rgb = vec3(dot(c.rgb, vec3(0.299, 0.587, 0.114)));\n\tCOLOR = c;\n}\n"

var farm := {}
var title: Label
var scroll: TouchScrollContainer
## Each card by building type, and each row's key (tests read them).
var cards := {}
var keys := {}
## type -> Texture2D, the animal's picture (the town's BlueprintThumbs); null draws none.
var pictures := Callable()
## The building id whose purchase is out, 0 when none (`hold`).
var holding := 0
## Close at the foot; toasts sit over it (the design's F7 / F8), as over a drawer's decision area.
var close_button: Control
var _list: VBoxContainer
## Whether the words are in the game's language (the sheet auto-translates, SEN-C-655); English until it is in a tree.
var translating := false
static var _grey_shader: Shader

func _init(farm_: Dictionary, pictures_ := Callable()) -> void:
	super(HEIGHT)
	pad = 16.0
	name = "AnimalsSheet"
	pictures = pictures_
	title = UiKit.label(COPY.title, UiTokens.STYLE_C14_XB)
	title.name = "Title"
	body.add_child(title)
	_gap(body, 4.0)
	scroll = TouchScrollContainer.new()
	scroll.name = "Cards"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(scroll)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override(&"separation", CARD_GAP)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	_gap(body, 6.0)
	var close := UiDismissButton.new(Upgrade.COPY.close)
	close.name = "Close"
	close.pressed.connect(func(): close_requested.emit())
	body.add_child(close)
	close_button = close
	refresh(farm_)

## SEN-C-655: entering a tree, a changed locale or auto_translate_mode re-read the words (as UiItemCell's quick name).
func _notification(what: int) -> void:
	if (what == NOTIFICATION_ENTER_TREE or what == NOTIFICATION_TRANSLATION_CHANGED) and _list != null and is_inside_tree():
		var now := can_auto_translate()
		if now == translating and not now: return   # English stays English
		translating = now
		title.text = say(COPY.title, now)
		var held := holding
		refresh(farm)
		if held != 0: hold(held)

func action_area() -> Control: return close_button if close_button != null and close_button.is_visible_in_tree() else null

## What the sheet shows for a farm (pure; tests read it): one entry per row, {type, name (the game's language), en (the
## English name, ROWS), house (English), building (id, 0 when not built), animal (the kind its picture shows), built,
## count, max, tiles: [{id, name, have, need}] (the feed, then Coins; none when not built or full), reason} — `reason`
## the key's gap in the server's order, "" when it can be bought. With `translate` (the UI auto-translates) names,
## tiles and reasons are in the game's language, else English.
static func model(rules: Dictionary, farm_: Dictionary, translate := false) -> Array:
	var out: Array = []
	var bag: Dictionary = farm_.get("bag", {})
	for row: Dictionary in ROWS:
		var type := str(row.type)
		var rule: Dictionary = rules.get("buildings", {}).get(type, {}).get("livestock", {})
		if rule.is_empty(): continue
		var house := str(Building.kind(type).get("name", type.capitalize()))
		var b := {}
		for x: Dictionary in ParcelFarm.buildings_of(farm_):
			if str(x.type) == type:
				b = x
				break
		var looks: Array = rule.animals
		var entry := {"type": type, "name": say(str(row.name), translate), "en": str(row.name), "house": house, "building": int(b.get("id", 0)), "animal": str(looks[0]),
			"built": not b.is_empty(), "count": 0, "max": int(rule.get("buy", {}).get("max", looks.size())), "tiles": [], "reason": ""}
		var refusal := ParcelFarm.buy_animal_refusal(rules, farm_, b)
		if not b.is_empty():
			var herd: Array = b.get("animals", [])
			entry.count = herd.size()
			if not herd.is_empty(): entry.animal = str(herd[0])
			var next := ParcelFarm.next_animal(rule, herd.size())
			if not next.is_empty():
				var feed := str(rule.feed)
				entry.tiles = [{"id": feed, "name": say(ParcelItems.name_of(feed), translate), "have": int(bag.get(feed, 0)), "need": int(next.feed)},
					{"id": "coins", "name": say(COPY.coins_tile, translate), "have": int(farm_.get("coins", 0)), "need": int(next.coins)}]
		entry.reason = reason_of(refusal, house, translate)
		out.append(entry)
	return out

## A refusal in the key's words (LOCK-10; SEN-C-599#19): `Coop needed`, `Coop full`, `Need 3 more Carrot`,
## `Need 120 more coins`; "" when there is none. `house` is the building's English name (the table's lines hold it).
static func reason_of(refusal: Dictionary, house: String, translate := false) -> String:
	var d: Dictionary = refusal.get("detail", {})
	match str(refusal.get("code", "")):
		"": return ""
		"ANIMAL_LIMIT": return say(COPY.full % house, translate)
		"NOT_ENOUGH": return short_of(ParcelItems.name_of(str(d.item)), int(d.need) - int(d.have), translate)
		"NOT_ENOUGH_COINS": return say(COPY.coins, translate) % (int(d.need) - int(d.coins))
	# NO_BUILDING, and a house this client cannot sell for (NOT_LIVESTOCK / NOT_FOR_SALE): it cannot be bought here.
	return say(COPY.needed % house, translate)

## SEN-C-655: one of this sheet's words; with `translate` (the UI auto-translates) in the game's language
## (L10n.scoped with CONTEXT), else as it is.
static func say(source: String, translate: bool) -> String:
	return L10n.scoped(source, CONTEXT) if translate else source

## `Need 3 more Carrot`: with `translate`, the feed's own line (`Need %d more Carrot`); a feed with none (no rule has
## one) stays wholly English, never half translated.
static func short_of(item: String, count: int, translate := false) -> String:
	var line := COPY.short.replace("%s", item)
	return say(line, translate) % count

## `Chicken added` for row name `english` (ROWS); with `translate` in the game's language.
static func added(english: String, translate := false) -> String:
	return say(COPY.added % english, translate)

## New farm from the store: the cards follow it (and any hold is over).
func refresh(farm_: Dictionary) -> void:
	farm = farm_
	holding = 0
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	cards = {}
	keys = {}
	for entry: Dictionary in model(ParcelFarm.rules(), farm, translating):
		var card := _card(entry)
		_list.add_child(card)
		cards[entry.type] = card

## SEN-C-599#45 ①: `building`'s purchase is out: its key shows three dots, every key is still until refresh().
func hold(building: int) -> void:
	holding = building
	for type: String in keys:
		var key: UiCommandButton = keys[type]
		var mine := int(key.get_meta(&"building", 0)) == building
		key.phase = CommandLifecycle.State.PENDING if mine else CommandLifecycle.State.SUBMITTING
		if mine:
			key.label = ""
			var dots := _Dots.new()
			dots.name = "Dots"
			dots.set_anchors_preset(Control.PRESET_FULL_RECT)
			dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
			key.add_child(dots)

func _card(entry: Dictionary) -> Control:
	var card := PanelContainer.new()
	card.name = "Card_%s" % entry.type
	var box := UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, CARD_RADIUS, UiTokens.COLOR_BORDER, UiTokens.STROKE_DEFAULT)
	card.add_theme_stylebox_override(&"panel", box.with_margins(CARD_PAD - 2.0, CARD_PAD, CARD_PAD, CARD_PAD))
	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 10)
	card.add_child(col)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	col.add_child(row)
	var art: Texture2D = pictures.call(str(entry.animal)) if pictures.is_valid() else null
	var icon := UiKit.icon(art, ICON)
	icon.name = "Icon"
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if not bool(entry.built):
		icon.material = _grey()
		icon.modulate.a = DIM_ALPHA
	row.add_child(icon)
	var head := HBoxContainer.new()
	head.add_theme_constant_override(&"separation", 8)
	head.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.alignment = BoxContainer.ALIGNMENT_BEGIN
	row.add_child(head)
	var name_ := UiKit.label(str(entry.name), UiTokens.STYLE_ROW_TITLE_XB15)
	name_.name = "Name"
	name_.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(name_)
	if bool(entry.built):
		var full := int(entry.count) >= int(entry.max)
		var count := UiKit.label(COPY.count % [int(entry.count), int(entry.max)], UiTokens.STYLE_C13_XB,
			UiTokens.COLOR_DISABLED_INK if full else UiTokens.COLOR_SECONDARY)
		count.name = "Count"
		count.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(count)
	var tiles: Array = []
	for t: Dictionary in entry.tiles:
		var tile_art: Texture2D = UiArt.COIN if t.id == "coins" else ParcelItems.icon_of(str(t.id))
		var tile := UiNeedTile.new(str(t.name), int(t.have), int(t.need), UiNeedTile.Size.S, tile_art)
		tile.name = "Need_%s" % t.id
		tiles.append(tile)
	if not tiles.is_empty():
		# One line at the row's right end (the design's F2), not the kit's wrap group: the row leaves them their width.
		var needs := HBoxContainer.new()
		needs.name = "Needs"
		needs.add_theme_constant_override(&"separation", int(UiTokens.SIZE_NEED_TILE_GAP_X))
		needs.size_flags_horizontal = Control.SIZE_SHRINK_END
		needs.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		for t in tiles: needs.add_child(t)
		row.add_child(needs)
	var key := UiCommandButton.new(say(COPY.buy, translating), UiCommandButton.Kind.PRIMARY, true)
	key.name = "Buy"
	key.custom_minimum_size.y = KEY_H
	key.sends = true
	key.reason = str(entry.reason)
	key.set_meta(&"building", int(entry.building))
	var id := int(entry.building)
	key.activated.connect(func(): if holding == 0: buy_requested.emit(id))
	key.unavailable_pressed.connect(func(_r: String): _refused(key, tiles))
	col.add_child(key)
	keys[entry.type] = key
	return card

## M-02: the grey key shakes and the first short tile flashes amber; nothing is sent.
func _refused(key: Control, tiles: Array) -> void:
	UiMotion.shake(key)
	for t in tiles:
		var tile := t as UiNeedTile
		if tile != null and tile.state() == UiNeedTile.State.SHORT:
			UiMotion.flash(tile, UiTokens.COLOR_AMBER)
			return

static func _grey() -> ShaderMaterial:
	if _grey_shader == null:
		_grey_shader = Shader.new()
		_grey_shader.code = _GREY
	var m := ShaderMaterial.new()
	m.shader = _grey_shader
	return m

func _gap(parent: Control, h: float) -> void:
	var c := Control.new()
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.custom_minimum_size.y = h
	parent.add_child(c)

## The pressed key's in-flight mark (the design's F6): three white dots, the 2nd and 3rd fainter.
class _Dots extends Control:
	const SIDE := 6.0
	const GAP := 5.0
	func _draw() -> void:
		var mid := size * 0.5
		for i in 3:
			var x := mid.x + (float(i) - 1.0) * (SIDE + GAP)
			draw_circle(Vector2(x, mid.y), SIDE * 0.5, Color(1, 1, 1, [1.0, 0.7, 0.4][i]))
