extends "res://scenes/dynamic_farm/shop_panel.gd"
## SEN-C-777 (the dynamic farm's batch 4, C-748 final §8 R18–R22; LOCK-07 / LOCK-11 reused): a processing building's panel on
## the farm, opened from its icon button or name strip (workshop_doors.gd) once the player has walked up to it. The 336-wide
## modal panel of Scott's and Jasmine's (shop_panel.gd): the building's name on the tag, ✕, nothing at the foot.
## - The queue card first: `Queue 1h 20m of 10h` (what is queued from now against the 10 or 16 hours), a line per queued batch
##   (`Wheat Flour 3/5 · 6m left`; done ones `Wheat Flour 5/5`), and its keys: `Collect 3` (primary) while goods are done,
##   `Again` (one more of the last recipe queued here) and `Fill` (as many more of it as the queue and the bag allow).
## - A HAND-IN row (UiHandInRow, as Scott's cards) per recipe the building makes, in the rules' order: the good's icon and name,
##   `3m · 12 coins` (machine time, Jasmine's price), what one takes as NEED-TILE S, and its key: `Make` (one more queued), a
##   gate on the key (`Farm Lv3 needed`, `Cooking Lv2 needed`, `Queue full`), a grey `Make` when an input is short (the amber
##   tile shows it) — or, when the short input is another workshop's good and that workshop stands, the secondary `Make Wheat
##   Flour first` (C-748 §8 “先做 X”), which queues what is missing there.
## - The workbench also lists its tools, fish traps and pea bait (`Tools`), made at once: `Craft`, the gate, `Owned` once a
##   one-off is made; a fish trap shows the next one to make.
## The panel only reports (`command_requested` with the command); the farm sends it and redraws the panel from the answer
## (refresh). Copy: ProcessingCopy (PM finalises per C-45).
signal command_requested(command: Dictionary)

const ParcelFarm = preload("res://modules/dynamic_farm/parcel_farm.gd")
const ParcelItems = preload("res://modules/dynamic_farm/parcel_items.gd")
const Processing = preload("res://modules/dynamic_farm/parcel_processing.gd")
const Skills = preload("res://modules/dynamic_farm/parcel_skills.gd")
const Building = preload("res://modules/dynamic_farm/farm_building.gd")
const Copy = preload("res://modules/dynamic_farm/processing_copy.gd")
const ICON := 40.0
const CARD_GAP := 10
const CARD_RADIUS := 16.0
const CARD_PAD := 10.0
## The queue card's times tick this often (s).
const TICK_S := 1.0

## SEN-C-777: the recipe last queued in each building on this device (`Again`, `Fill`), by building id.
static var last_recipe := {}

var farm := {}
var building_id := 0
## The server's clock (ms), the farm's server_now.
var now_ms: Callable
## The cards' scroll, the queue card, the recipe and tool cards and keys by id (tests read them).
var scroll: ScrollContainer
var queue_card: Control
var queue_keys := {}
var cards := {}
var keys := {}
var _list: VBoxContainer
var _tick := 0.0
## The model drawn last (the tick redraws only when it changes).
var _shown := {}

func _init(farm_: Dictionary, building: int, now_ms_: Callable) -> void:
	var b := _building(farm_, building)
	super(str(Building.kind(str(b.get("type", ""))).get("name", "")), UiArt.hero("home"))
	name = "WorkshopPanel"
	building_id = building
	now_ms = now_ms_
	_list = VBoxContainer.new()
	_list.name = "Cards"
	_list.add_theme_constant_override(&"separation", CARD_GAP)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll = scrolling(_list)
	refresh(farm_)

static func _building(farm_: Dictionary, id: int) -> Dictionary:
	for b: Dictionary in ParcelFarm.buildings_of(farm_): if int(b.id) == id: return b
	return {}

## What the panel shows (pure; tests read it): {type, name, queue: {line, batches: [{recipe, name, done, count, left}], ready,
## collect, again, fill: {count, reason}}, rows: [{id, name, facts, tiles, reason, label, primary, command}], tools: [...]}.
## A row's `command` is what its key sends (null when grey), `label` its words, `reason` its grey words ("" when it can go).
static func model(rules: Dictionary, farm_: Dictionary, id: int, now: int) -> Dictionary:
	var b := _building(farm_, id)
	var type := str(b.get("type", ""))
	var p: Dictionary = rules.get("processing", {})
	var out := {"type": type, "name": str(Building.kind(type).get("name", "")), "rows": [], "tools": []}
	if b.is_empty() or Processing.workshop_skill(rules, type).is_empty(): return out
	# The queue.
	var batches: Array = []
	for j: Dictionary in b.get("jobs", []):
		var done := Processing.job_done(j, now)
		var left := Processing.job_end(j) - now
		batches.append({"recipe": str(j.recipe), "name": ParcelItems.name_of(str(j.recipe)), "done": done, "count": int(j.count),
			"left": P0Logic.span(float(maxi(0, left))) if done < int(j.count) else ""})
	var hours := Processing.queue_hours(rules, farm_)
	var queued := Processing.queue_end(b, now) - now
	var ready := Processing.goods_ready(b, now)
	var last := str(last_recipe.get(id, ""))
	if (b.get("jobs", []) as Array).size() > 0: last = str((b.jobs as Array).back().recipe)
	# Building ids are a plot's own: a recipe remembered for another plot's building of that id is not this one's.
	if str(p.get("recipes", {}).get(last, {}).get("building", "")) != type: last = ""
	var again := {"command": null, "reason": ""}
	var fill := {"count": 0, "command": null}
	if not last.is_empty() and p.get("recipes", {}).has(last):
		var refusal := Processing.process_refusal(rules, farm_, b, last, 1, now)
		again.reason = _reason(refusal, rules)
		if str(refusal.code).is_empty(): again.command = {"type": "process", "building": id, "recipe": last, "count": 1}
		fill.count = Processing.process_room(rules, farm_, b, last, now)
		if int(fill.count) > 0: fill.command = {"type": "process", "building": id, "recipe": last, "count": int(fill.count)}
	out.queue = {"line": Copy.QUEUE % [P0Logic.span(queued), hours] if queued > 0 else Copy.QUEUE_EMPTY, "batches": batches, "ready": ready,
		"collect": {"type": "collect_goods", "building": id} if ready > 0 else null, "last": last, "again": again, "fill": fill}
	# The recipes.
	var prices: Dictionary = rules.get("economy", {}).get("sell_prices", {})
	var bag: Dictionary = farm_.get("bag", {})
	for rid: String in Processing.recipes_at(rules, type):
		var rec: Dictionary = p.recipes[rid]
		var tiles: Array = []
		for item: String in rec.items:
			tiles.append({"id": item, "name": ParcelItems.name_of(item), "have": int(bag.get(item, 0)), "need": int(rec.items[item])})
		var refusal := Processing.process_refusal(rules, farm_, b, rid, 1, now)
		var row := {"id": rid, "name": ParcelItems.name_of(rid), "facts": Copy.row_facts(int(rec.seconds), int(prices.get(rid, 0))),
			"tiles": tiles, "reason": _reason(refusal, rules), "label": Copy.MAKE, "primary": true, "command": null}
		if str(refusal.code).is_empty(): row.command = {"type": "process", "building": id, "recipe": rid, "count": 1}
		elif refusal.code == "NOT_ENOUGH":
			var first := _first(rules, farm_, str(refusal.detail.item), int(refusal.detail.need) - int(refusal.detail.have), now)
			if not first.is_empty():
				row.label = Copy.FIRST % ParcelItems.name_of(str(refusal.detail.item))
				row.reason = ""
				row.primary = false
				row.command = first
		out.rows.append(row)
	# The workbench's things made at once: per item, the craft that makes its next one.
	if str(p.get("crafts_at", "")) == type:
		var seen := {}
		for cid: String in p.get("crafts", {}):
			var item := Processing.craft_item(cid, p.crafts[cid])
			if seen.has(item): continue
			seen[item] = true
			var next := Processing.next_craft(rules, farm_, item)
			var shown := next if not next.is_empty() else cid
			var c: Dictionary = p.crafts[shown]
			var tiles: Array = []
			for x: String in c.items:
				tiles.append({"id": x, "name": ParcelItems.name_of(x), "have": int(bag.get(x, 0)), "need": int(c.items[x])})
			var tool := {"id": item, "craft": shown, "name": ParcelItems.name_of(item), "owned": next.is_empty(), "tiles": tiles,
				"label": Copy.CRAFT, "reason": "", "command": null}
			if next.is_empty(): tool.reason = Copy.OWNED
			else:
				var refusal := Processing.craft_refusal(rules, farm_, b, next, 1)
				tool.reason = Copy.CRAFT if str(refusal.code) == "NOT_ENOUGH" else _reason(refusal, rules)
				if str(refusal.code).is_empty(): tool.command = {"type": "craft", "building": id, "craft": next, "count": 1}
			out.tools.append(tool)
	return out

## “Make X first”: the process command that queues `short` more of `item` where it is made (a standing workshop of the recipe's
## type that can take them now), {} when none can.
static func _first(rules: Dictionary, farm_: Dictionary, item: String, short: int, now: int) -> Dictionary:
	var rec: Dictionary = rules.get("processing", {}).get("recipes", {}).get(item, {})
	if rec.is_empty(): return {}
	for b: Dictionary in ParcelFarm.buildings_of(farm_):
		if str(b.type) != str(rec.building): continue
		var n := mini(short, Processing.process_room(rules, farm_, b, item, now))
		if n > 0: return {"type": "process", "building": int(b.id), "recipe": item, "count": n}
	return {}

## A refusal in the key's words: gates written, short of an input the verb grey (the amber tile shows it); "" when it can go.
static func _reason(refusal: Dictionary, rules: Dictionary) -> String:
	var d: Dictionary = refusal.get("detail", {})
	match str(refusal.get("code", "")):
		"": return ""
		"CONDITION_NOT_MET": return Copy.FARM_NEEDED % int(d.min_level) if d.get("min_level") != null else Copy.MAKE
		"SKILL_LOW": return Copy.SKILL_NEEDED % [str(Skills.NAMES.get(str(d.skill), str(d.skill).capitalize())), int(d.need)]
		"QUEUE_FULL": return Copy.QUEUE_FULL
		"ALREADY_OWNED": return Copy.OWNED
	return Copy.MAKE

## M-06 on opening: the cards.
func entering() -> Array: return [queue_card] + cards.values()

## New farm from the store (or the clock): the cards follow it.
func refresh(farm_: Dictionary) -> void:
	farm = farm_
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	cards = {}
	keys = {}
	queue_keys = {}
	var m := model(ParcelFarm.rules(), farm, building_id, int(now_ms.call()))
	_shown = m
	if not m.has("queue"): return
	queue_card = _queue_card(m.queue)
	_list.add_child(queue_card)
	if not m.tools.is_empty(): _list.add_child(_section(Copy.RECIPES))
	for row: Dictionary in m.rows:
		var card := _row_card(row.id, row.name, row.facts, row.tiles, row.label, row.reason, row.command, row.primary)
		_list.add_child(card)
		cards[row.id] = card
	if m.tools.is_empty(): return
	_list.add_child(_section(Copy.TOOLS))
	for t: Dictionary in m.tools:
		var card := _row_card(t.id, t.name, "", t.tiles, t.label, t.reason, t.command, true, bool(t.owned))
		_list.add_child(card)
		cards[t.id] = card

## Follows the clock while open (the save is not read again: done items show by it): redrawn only when what it shows changes
## (a time's minute, an item done, a key's state), so a key under a finger is not swapped mid-tap.
func _process(dt: float) -> void:
	_tick += dt
	if _tick < TICK_S or closing: return
	_tick = 0.0
	if model(ParcelFarm.rules(), farm, building_id, int(now_ms.call())) != _shown: refresh(farm)

func _section(title: String) -> Label:
	var l := UiKit.label(title, UiTokens.STYLE_C13_XB, UiTokens.COLOR_SECONDARY)
	l.name = "Section_" + title
	return l

func _panel_card(card_name: String) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = card_name
	var box := UiStyleBox.make(UiTokens.COLOR_SURFACE_RAISED, CARD_RADIUS, UiTokens.COLOR_BORDER, UiTokens.STROKE_DEFAULT)
	card.add_theme_stylebox_override(&"panel", box.with_margins(CARD_PAD, CARD_PAD, CARD_PAD, CARD_PAD))
	return card

func _queue_card(q: Dictionary) -> Control:
	var card := _panel_card("Queue")
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 6)
	card.add_child(box)
	var line := UiKit.label(str(q.line), UiTokens.STYLE_C13_XB)
	line.name = "Line"
	box.add_child(line)
	for bt: Dictionary in q.batches:
		var text := "%s %d/%d" % [bt.name, int(bt.done), int(bt.count)]
		if int(bt.done) < int(bt.count): text += " · " + Copy.LEFT % str(bt.left)
		var l := UiKit.label(text, UiTokens.STYLE_C12_B, UiTokens.COLOR_SECONDARY)
		l.name = "Batch_%s" % bt.recipe
		box.add_child(l)
	var row := HBoxContainer.new()
	row.name = "Keys"
	row.add_theme_constant_override(&"separation", 8)
	box.add_child(row)
	if q.collect != null:
		var collect := UiCommandButton.new(Copy.COLLECT_N % int(q.ready), UiCommandButton.Kind.PRIMARY, true)
		collect.name = "Collect"
		collect.sends = true
		var c: Dictionary = q.collect
		collect.activated.connect(func(): command_requested.emit(c))
		row.add_child(collect)
		queue_keys.collect = collect
	if not str(q.last).is_empty():
		var again := UiCommandButton.new(Copy.AGAIN, UiCommandButton.Kind.SECONDARY, true)
		again.name = "Again"
		again.sends = true
		again.reason = "" if q.again.command != null else str(q.again.reason)
		var ac = q.again.command
		again.activated.connect(func(): if ac != null: command_requested.emit(ac))
		row.add_child(again)
		queue_keys.again = again
		var fill := UiCommandButton.new(Copy.FILL, UiCommandButton.Kind.SECONDARY, true)
		fill.name = "Fill"
		fill.sends = true
		fill.reason = "" if q.fill.command != null else Copy.FILL
		var fc = q.fill.command
		fill.activated.connect(func(): if fc != null: command_requested.emit(fc))
		row.add_child(fill)
		queue_keys.fill = fill
	row.visible = row.get_child_count() > 0
	return card

func _row_card(id: String, title: String, facts: String, tiles_: Array, label: String, reason: String, command: Variant, primary: bool,
		owned := false) -> Control:
	var card := _panel_card("Card_%s" % id)
	var row := UiHandInRow.new()
	card.add_child(row)
	var icon := UiKit.icon(ParcelItems.icon_of(id), ICON)
	icon.name = "Icon"
	row.set_picture(icon)
	var name_ := UiKit.label(title, UiTokens.STYLE_ROW_TITLE_XB15)
	name_.name = "Name"
	name_.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.lines.add_child(name_)
	if not facts.is_empty():
		var f := UiKit.label(facts, UiTokens.STYLE_C12_B, UiTokens.COLOR_SECONDARY)
		f.name = "Facts"
		row.lines.add_child(f)
	if owned:
		var done := UiKit.label(Copy.OWNED, UiTokens.STYLE_C12_XB, UiTokens.COLOR_SECONDARY)
		done.name = "Owned"
		row.set_key(done)
		return card
	var tiles: Array = []
	for t: Dictionary in tiles_:
		var tile := UiNeedTile.new(str(t.name), int(t.have), int(t.need), UiNeedTile.Size.S, ParcelItems.icon_of(str(t.id)))
		tile.name = "Need_%s" % t.id
		tiles.append(tile)
	row.set_tiles(tiles)
	var key := UiCommandButton.new(label, UiCommandButton.Kind.PRIMARY if primary else UiCommandButton.Kind.SECONDARY, true)
	key.name = "Key"
	key.sends = true
	key.fit_text = true
	key.reason = reason
	key.activated.connect(func(): if command != null: command_requested.emit(command))
	key.unavailable_pressed.connect(func(_r: String): UiHandInRow.refuse(key, tiles))
	row.set_key(key)
	keys[id] = key
	return card
