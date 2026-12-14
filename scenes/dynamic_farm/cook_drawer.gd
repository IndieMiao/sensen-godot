extends UiDrawer
## The cottage's cooking drawer (C-224, LOCK-20 v5 structure kept): two tabs only, Cookbook and Experiment, and one key,
## `Cook`. Cookbook lists the recipes (the owner's fifteen, SEN-Q-342) as rows — the dish, its minigame's mark at the
## right (LOCK-20 增补, SEN-Q-360: the recipe row's game icon); a row the bag cannot cook is greyed with its mark, a row
## behind a kitchen upgrade (SEN-C-225) shows a lock and the upgrade's name. Experiment is the bag's cooking ingredients;
## tapping one puts it in the pot (the A′ card above, the kitchen's), and a mix that is an unlocked recipe cooks as that
## recipe and its game; any other mix is an `Unknown dish` (no mystery dish: none is in the owner's table).
## The drawer only says what is chosen and asks to cook (`cook_requested(recipe, pick)`); the kitchen sends it.
signal selection_changed
signal cook_requested(recipe: String, pick: Dictionary)
signal tab_changed(index: int)

const Kitchen = preload("res://modules/dynamic_farm/parcel_kitchen.gd")
const KitchenCopy = preload("res://modules/dynamic_farm/kitchen_copy.gd")
const Glyphs = preload("res://scenes/dynamic_farm/cook_glyphs.gd")
const MAX_MIX := 4
## Experiment's grid: the bags' slots and gaps, as many columns as the drawer's width holds, at least the bags' three
## (V-871: a fixed five pushed the drawer past a 360-wide screen).
const MIN_COLUMNS := 3

var rules := {}
var farm := {}
var stove_free := true
var tab := 0
## Cookbook: the selected recipe ("" none). Experiment: the items put in, {item: count}, in the order they went in.
var recipe := ""
var mix := {}
var cook_button: UiCommandButton
var _tabs: UiSegmentTab
var _list: VBoxContainer
var _scroll: TouchScrollContainer
var _grid: GridContainer
## Experiment's content in the scroll: the grid centred in the drawer's width (C-262, V-883: three columns at 1080 wide
## left ~240 px on the right only), as the bag panels' grids are.
var _grid_box: CenterContainer
var _rows := {}

func _init(height_: float, rules_: Dictionary, farm_: Dictionary) -> void:
	super(height_)
	rules = rules_
	farm = farm_
	pad = UiTokens.SPACE_PAGE
	name = "CookDrawer"
	body.add_theme_constant_override(&"separation", 10)
	_tabs = UiSegmentTab.new([{label = "%s %d/%d" % [KitchenCopy.COOKBOOK, _unlocked_count(), _recipes().size()]},
		{label = KitchenCopy.EXPERIMENT}], 0)
	_tabs.name = "Tabs"
	_tabs.changed.connect(func(i: int): set_tab(i))
	body.add_child(_tabs)
	_scroll = TouchScrollContainer.new()
	_scroll.name = "Scroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(_scroll)
	_list = VBoxContainer.new()
	_list.name = "Recipes"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 6)
	_scroll.add_child(_list)
	_grid_box = CenterContainer.new()
	_grid_box.name = "IngredientsBox"
	_grid_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid = GridContainer.new()
	_grid.name = "Ingredients"
	_grid.columns = MIN_COLUMNS
	_grid_box.add_child(_grid)
	_grid.add_theme_constant_override(&"h_separation", int(UiTokens.SIZE_PANEL_SLOT_GAP))
	_grid.add_theme_constant_override(&"v_separation", int(UiTokens.SIZE_PANEL_ROW_GAP))
	cook_button = UiCommandButton.new(KitchenCopy.COOK)
	cook_button.name = "Cook"
	cook_button.sends = true
	cook_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cook_button.activated.connect(_on_cook)
	body.add_child(cook_button)
	refresh()

func _notification(what: int) -> void:
	# The tab not shown is out of the tree: it goes with the drawer.
	if what == NOTIFICATION_PREDELETE:
		for c in [_list, _grid_box]: if is_instance_valid(c) and c.get_parent() == null: c.free()
	if what == NOTIFICATION_RESIZED and _grid != null:
		var step := UiTokens.SIZE_PANEL_SLOT + UiTokens.SIZE_PANEL_SLOT_GAP
		_grid.columns = maxi(MIN_COLUMNS, floori((size.x - 2.0 * pad + UiTokens.SIZE_PANEL_SLOT_GAP) / step))

func _recipes() -> Dictionary: return rules.get("kitchen", {}).get("recipes", {})

func _unlocked_count() -> int:
	var n := 0
	for id in _recipes(): if open(_recipes()[id]): n += 1
	return n

## SEN-C-777: the recipe is open: its tier's Cooking level reached and its kitchen upgrade (if any) built.
func open(rec: Dictionary) -> bool:
	return Kitchen.unlocked(farm, rec) and Kitchen.skill_refusal(rules, farm, rec).is_empty()

## What holds a recipe back, as its row's lock says it: SEN-C-777 `Cooking Lv3` before the tier's level, then the kitchen upgrade it
## needs (SEN-C-225); "" when open.
func lock_text(rec: Dictionary) -> String:
	var low := Kitchen.skill_refusal(rules, farm, rec)
	if not low.is_empty(): return KitchenCopy.COOKING_LV % int(low.detail.need)
	if not Kitchen.unlocked(farm, rec): return KitchenCopy.LOCKED_RACK if str(rec.unlock) == "spice_rack" else KitchenCopy.LOCKED_WING
	return ""

## Cookbook (0) or Experiment (1).
func set_tab(i: int) -> void:
	tab = clampi(i, 0, 1)
	_tabs.selected = tab
	var content: Control = _list if tab == 0 else _grid_box
	if content.get_parent() != _scroll:
		var old := _scroll.get_child(0)
		_scroll.remove_child(old)
		_scroll.add_child(content)
	refresh()
	tab_changed.emit(tab)
	selection_changed.emit()

## Redraws from the save the kitchen holds (`farm`).
func refresh() -> void:
	if tab == 0: _draw_cookbook()
	else: _draw_experiment()
	_refresh_key()

func set_farm(f: Dictionary) -> void:
	farm = f
	refresh()

# ---------------------------------------------------------------- Cookbook
## Rows in the rules' order: cookable first is P0's Can cook sort; here the owner's order stays and the greyed rows say it.
func _draw_cookbook() -> void:
	for c in _list.get_children():
		_list.remove_child(c)
		c.queue_free()
	_rows = {}
	for id: String in _recipes():
		var row := _RecipeRow.new(id, _recipes()[id], self)
		row.name = "Row_" + id
		row.pressed.connect(func(): select(id))
		_list.add_child(row)
		_rows[id] = row
	if recipe == "" or not _recipes().has(recipe):
		for id: String in _recipes():
			if can_cook(id):
				recipe = id
				break
	if recipe == "" and not _recipes().is_empty(): recipe = _recipes().keys()[0]
	for id in _rows: (_rows[id] as _RecipeRow).selected = id == recipe

func select(id: String) -> void:
	recipe = id
	for r in _rows: (_rows[r] as _RecipeRow).selected = r == id
	_refresh_key()
	selection_changed.emit()

## Cookbook opens on `id` (C-262: the dish last cooked, also when the bag no longer holds enough — the key says what is
## missing), its row scrolled into view; an id the rules do not have keeps the default.
func show_recipe(id: String) -> void:
	if not _recipes().has(id): return
	select(id)
	if _rows.has(id): _scroll_to(_rows[id])

## Scrolls Cookbook to `row` once the drawer is in the tree and laid out.
func _scroll_to(row: Control) -> void:
	if not is_inside_tree(): await tree_entered
	for i in 2: await get_tree().process_frame
	if is_instance_valid(row) and row.is_inside_tree() and row.get_parent() == _list and _list.get_parent() == _scroll:
		_scroll.ensure_control_visible(row)

## The bag holds what the recipe takes (and it is unlocked).
func can_cook(id: String, pick := {}) -> bool:
	var rec: Dictionary = _recipes().get(id, {})
	return not rec.is_empty() and open(rec) and not Kitchen.ingredients_for(rules, farm, rec, pick).has("code")

# ---------------------------------------------------------------- Experiment
## The bag's items that some recipe takes (by name or in its group), left after what is in the pot.
func ingredients() -> Array:
	var wanted := {}
	var k: Dictionary = rules.get("kitchen", {})
	for rec: Dictionary in _recipes().values():
		for key: String in rec.items:
			if key.begins_with("@"):
				for m in k.groups.get(key.substr(1), []): wanted[m] = true
			else: wanted[key] = true
	var out: Array = []
	for id: String in farm.get("bag", {}):
		if wanted.has(id) and int(farm.bag[id]) > 0: out.append(id)
	return out

func _draw_experiment() -> void:
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	for id: String in ingredients():
		var left := int(farm.bag[id]) - int(mix.get(id, 0))
		var slot := UiBagSlot.new()
		slot.name = "Item_" + id
		slot.item = {"id": id, "icon": KitchenCopy.item_icon(id), "qty": left}
		slot.state = UiBagSlot.State.FILLED if left > 0 else UiBagSlot.State.LOCKED
		slot.tapped.connect(func(x: String): add(x))
		_grid.add_child(slot)

## Puts one `id` in the pot (Experiment).
func add(id: String) -> void:
	var total := 0
	for x in mix: total += int(mix[x])
	if total >= MAX_MIX or int(farm.get("bag", {}).get(id, 0)) - int(mix.get(id, 0)) <= 0: return
	mix[id] = int(mix.get(id, 0)) + 1
	refresh()
	selection_changed.emit()

## Takes one `id` out of the pot again (the A′ card's ✕).
func remove(id: String) -> void:
	if not mix.has(id): return
	mix[id] = int(mix[id]) - 1
	if int(mix[id]) <= 0: mix.erase(id)
	refresh()
	selection_changed.emit()

## The unlocked recipe the mix is, with the picks its groups take: {recipe, pick}, or {}.
func match_mix() -> Dictionary:
	if mix.is_empty(): return {}
	var groups: Dictionary = rules.get("kitchen", {}).get("groups", {})
	for id: String in _recipes():
		var rec: Dictionary = _recipes()[id]
		if not open(rec): continue
		var left := mix.duplicate()
		var pick := {}
		var ok := true
		for key: String in rec.items:
			var need := int(rec.items[key])
			if not key.begins_with("@"):
				if int(left.get(key, 0)) != need:
					ok = false
					break
				left.erase(key)
				continue
			var found := ""
			for m in groups.get(key.substr(1), []):
				if int(left.get(m, 0)) == need:
					found = str(m)
					break
			if found == "":
				ok = false
				break
			left.erase(found)
			pick[key] = found
		if ok and left.is_empty(): return {"recipe": id, "pick": pick}
	return {}

# ---------------------------------------------------------------- the key
## The pot the drawer would cook: {recipe, pick} or {} with nothing to cook.
func chosen() -> Dictionary:
	if tab == 0: return {"recipe": recipe, "pick": {}} if recipe != "" else {}
	return match_mix()

## Why `Cook` is greyed, or "" when it can go (LOCK-20 ⑤: the reason on the key).
## SEN-C-754 (R6): before Cooking opens (farm Lv3) the key is grey `Farm Lv3 needed` (Jasmine's counter's words).
func cook_reason() -> String:
	var locked: Dictionary = Kitchen.Skills.open_refusal(rules, farm, "cooking")
	if not str(locked.code).is_empty() and locked.detail.get("min_level") != null: return "Farm Lv%d needed" % int(locked.detail.min_level)
	if not stove_free: return KitchenCopy.STOVE_BUSY
	if tab == 1:
		if mix.is_empty(): return KitchenCopy.ADD_INGREDIENT
		if match_mix().is_empty(): return KitchenCopy.UNKNOWN_DISH
		return ""
	if recipe == "": return KitchenCopy.ADD_INGREDIENT
	var rec: Dictionary = _recipes()[recipe]
	# SEN-C-777: a tier above the Cooking level says the level the key waits for.
	var low := Kitchen.skill_refusal(rules, farm, rec)
	if not low.is_empty(): return KitchenCopy.COOKING_NEEDED % int(low.detail.need)
	if not Kitchen.unlocked(farm, rec): return KitchenCopy.LOCKED_RACK if str(rec.unlock) == "spice_rack" else KitchenCopy.LOCKED_WING
	var got := Kitchen.ingredients_for(rules, farm, rec)
	if got.has("code"):
		var d: Dictionary = got.get("detail", {})
		return "Need %d %s" % [int(d.get("need", 1)) - int(d.get("have", 0)), KitchenCopy.item_name(str(d.get("item", "")))]
	return ""

func _refresh_key() -> void:
	var reason := cook_reason()
	cook_button.reason = reason

func _on_cook() -> void:
	var c := chosen()
	if c.is_empty() or cook_reason() != "": return
	cook_requested.emit(str(c.recipe), c.pick)

## One Cookbook row: the dish's icon and name, its minigame's mark at the right; greyed when the bag cannot cook it,
## a lock and the upgrade's name when an upgrade it needs is not built (SEN-C-225's); SEN-C-777: `Cooking Lv3` before its tier's level.
class _RecipeRow extends Button:
	var id := ""
	var selected := false:
		set(v): selected = v; queue_redraw()
	var _owner
	var _rec := {}
	func _init(id_: String, rec_: Dictionary, owner_) -> void:
		id = id_
		_rec = rec_
		_owner = owner_
		flat = true
		focus_mode = Control.FOCUS_NONE
		text = ""
		custom_minimum_size = Vector2(0, 44)
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 10
		row.offset_right = -10
		row.add_theme_constant_override(&"separation", 8)
		add_child(row)
		var locked: String = owner_.lock_text(rec_)
		var can: bool = owner_.can_cook(id_)
		var ink := UiTokens.COLOR_TEXT if can else UiTokens.COLOR_DISABLED_INK
		var dish := TextureRect.new()
		dish.texture = KitchenCopy.dish_icon(id_)
		dish.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		dish.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		dish.custom_minimum_size = Vector2(28, 28)
		dish.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		dish.modulate.a = 1.0 if can else 0.45
		dish.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(dish)
		var title := UiKit.label(KitchenCopy.dish_name(id_), UiTokens.STYLE_C13_XB, ink)
		title.name = "Title"
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.clip_text = true
		row.add_child(title)
		if not locked.is_empty():
			var lock := UiKit.label(locked, UiTokens.STYLE_C12_B, UiTokens.COLOR_DISABLED_INK)
			lock.name = "Lock"
			lock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			row.add_child(lock)
		var mark := TextureRect.new()
		mark.name = "Game"
		mark.texture = Glyphs.game_icon(Kitchen.game_of(owner_.rules.kitchen, rec_))
		mark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		mark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		mark.custom_minimum_size = Vector2(24, 24)
		mark.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mark.modulate.a = 1.0 if can else 0.45
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(mark)
	func _draw() -> void:
		var fill := Color(Glyphs.color("ui_primary"), 0.12) if selected else UiTokens.COLOR_SURFACE
		draw_style_box(UiStyleBox.make(fill, 10.0, Glyphs.color("ui_primary") if selected else UiTokens.COLOR_BORDER, 1.5 if selected else 1.0), Rect2(Vector2.ZERO, size))
