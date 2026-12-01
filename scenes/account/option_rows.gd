extends RefCounted
## A dropdown (OptionButton) whose list never fills the screen (SEN-C-320, the owner on SEN-C-319: the birthday lists
## should scroll, not cover the whole screen). The list is at most `rows` rows tall and the rest scrolls; it opens
## with the item picked in the middle of the list, or, while nothing is picked (the placeholder, item 0), with the
## item `rest` names there. Only the list's height and where it opens change: items, picking and the button stay.

## Godot's own size limit, so a list stays as wide as it wants to be.
const WIDE := 16384

## `rest`: func() -> int, the item to open on while nothing is picked; without it the list opens at its top.
static func limit(o: OptionButton, rows: int, rest := Callable()) -> void:
	var list := o.get_popup()
	list.about_to_popup.connect(func():
		# Placed by this height (below the button, as before); fit() then makes it exact.
		list.max_size = Vector2i(WIDE, height(o, rows))
		# The list is laid out after it is shown; this runs once it is up, before its first frame is drawn.
		fit.call_deferred(o, rows, opening_item(o, rest)))

## About the list's height for `rows` rows, measured on a list of the same kind under the same button (same theme).
static func height(o: OptionButton, rows: int) -> int:
	var probe := PopupMenu.new()
	for i in mini(rows, o.item_count): probe.add_radio_check_item(o.get_item_text(i))
	o.add_child(probe, false, Node.INTERNAL_MODE_BACK)
	var h := probe.get_contents_minimum_size().y
	o.remove_child(probe)
	probe.free()
	return ceili(h)

## The item the list opens on: the one picked, else `rest`'s, else the top.
static func opening_item(o: OptionButton, rest := Callable()) -> int:
	if o.selected > 0: return o.selected
	if rest.is_valid(): return clampi(int(rest.call()), 0, o.item_count - 1)
	return 0

## The open list: exactly `rows` rows tall (its own margins measured as laid out), item `index` in its middle (or as
## near as the list's ends allow).
static func fit(o: OptionButton, rows: int, index: int) -> void:
	var list := o.get_popup()
	if not list.visible or o.item_count == 0: return
	var scroll := _scroll_of(list)
	if scroll == null: return
	_lay_out(list, scroll)
	var bar := scroll.get_v_scroll_bar()
	var row := bar.max_value / o.item_count
	if o.item_count > rows and row > 0.0:
		var h := ceili(rows * row + list.size.y - scroll.size.y)
		list.max_size = Vector2i(WIDE, h)
		list.size = Vector2i(list.size.x, h)
		_lay_out(list, scroll)
	scroll.scroll_vertical = roundi((index + 0.5) * row - bar.page * 0.5)

## Sorts the containers from the list down to its scroll container now, outermost first, rather than later this frame.
static func _lay_out(list: PopupMenu, scroll: ScrollContainer) -> void:
	var chain: Array[Container] = []
	var n: Node = scroll
	while n != null and n != list:
		if n is Container: chain.push_front(n)
		n = n.get_parent()
	for c in chain: c.notification(Container.NOTIFICATION_SORT_CHILDREN)

## The list's own scroll container (an internal node of PopupMenu).
static func _scroll_of(list: PopupMenu) -> ScrollContainer:
	var found := list.find_children("*", "ScrollContainer", true, false)
	return null if found.is_empty() else found[0] as ScrollContainer

## The rows the open list shows (its height over one row), for tests and shots.
static func rows_shown(o: OptionButton) -> float:
	var scroll := _scroll_of(o.get_popup())
	if scroll == null or o.item_count == 0: return 0.0
	var bar := scroll.get_v_scroll_bar()
	return bar.page / (bar.max_value / o.item_count)

## The item in the middle of the open list, for tests and shots.
static func middle_item(o: OptionButton) -> int:
	var scroll := _scroll_of(o.get_popup())
	if scroll == null or o.item_count == 0: return -1
	var bar := scroll.get_v_scroll_bar()
	var row := bar.max_value / o.item_count
	return clampi(floori((scroll.scroll_vertical + bar.page * 0.5) / row), 0, o.item_count - 1)
