class_name UiPalette
## The primary colour as the running package draws it (SEN-C-687).
## The owner chose scheme C for the dynamic farm in SEN-Q-1076 (原话“改为方案C”, reconsidering SEN-Q-121's lime with
## white outlined text): the primary darkens to `action/primaryDynamicFarm` #6E9A2A, pressed `action/primaryPressedDynamicFarm`
## #5E8622, and the white text and icons on it keep white with no outline (SEN-C-674 v3 preview, SEN-C-533 D-1398 /
## V-1841: 3.32:1, pressed 4.28:1). Every part drawn in the primary changes with it: command keys, the NPC card's
## action bar, radio buttons, check boxes, switches, online dots, focus edges and carets. P0 keeps `action/primary`
## #94C242 with the §2.1 outline: the palette is P0's until the dynamic farm's map turns it on (DynamicFarmMap enters the
## tree), and back when the map leaves it.
## Code reads primary() / primary_pressed() where it used UiTokens.COLOR_PRIMARY / COLOR_ACTION_PRIMARY (and their
## pressed), at the time it builds or draws, never into a const. The theme's boxes and outlines are recoloured in place
## by use_dynamic_farm(), so theme variations (CmdPrimary, CtaBar, FilterChip, SegmentTab …) follow without code.
## The energy capsule and the farm's clay action keys have their own colours and do not change.

## The theme variations whose white text carries the §2.1 outline on the primary: scheme C drops it.
const ON_PRIMARY_OUTLINED := [&"CmdPrimary", &"CmdPrimaryCompact", &"CtaBar", &"TypeButtonOnAction", &"TypeHeadlineOnAction"]

static var dynamic_farm := false
## P0's outline sizes, kept while the dynamic farm's palette is on so turning it off restores them.
static var _p0_outline := {}

static func primary() -> Color:
	return UiTokens.COLOR_ACTION_PRIMARY_DYNAMIC_FARM if dynamic_farm else UiTokens.COLOR_ACTION_PRIMARY

static func primary_pressed() -> Color:
	return UiTokens.COLOR_ACTION_PRIMARY_PRESSED_DYNAMIC_FARM if dynamic_farm else UiTokens.COLOR_ACTION_PRIMARY_PRESSED

## The outline under white text on the primary: P0's §2.1 outline `size` px; none on the dynamic farm.
static func on_primary_outline_size(size: int) -> int:
	return 0 if dynamic_farm else size

## Turns the dynamic farm's palette on or off: the flag code reads, and the shared theme recoloured in place (its boxes'
## fills and edges in the primary or pressed colour, colours equal to them, the outline on the primary's white text).
## Controls built before keep the colours they copied; the dynamic farm turns it on before it builds anything.
static func use_dynamic_farm(on: bool) -> void:
	if on == dynamic_farm: return
	dynamic_farm = on
	recolor(UiKit.theme(), on)

## Recolours `th` to the dynamic farm's primary (on) or back to P0's (off). Idempotent: a box shared by several states
## is met once per state but only ever matches the colour it is moving away from.
static func recolor(th: Theme, on: bool) -> void:
	var p0 := [UiTokens.COLOR_ACTION_PRIMARY, UiTokens.COLOR_ACTION_PRIMARY_PRESSED]
	var df := [UiTokens.COLOR_ACTION_PRIMARY_DYNAMIC_FARM, UiTokens.COLOR_ACTION_PRIMARY_PRESSED_DYNAMIC_FARM]
	var swap := {}
	for i in p0.size(): swap[(p0[i] if on else df[i]).to_html(false)] = df[i] if on else p0[i]
	var seen := {}
	for type in th.get_stylebox_type_list():
		for name in th.get_stylebox_list(type):
			var box := th.get_stylebox(name, type)
			if box == null or seen.has(box): continue
			seen[box] = true
			for prop in [&"bg_color", &"border_color"]:
				if not prop in box: continue
				var c: Color = box.get(prop)
				var key := c.to_html(false)
				if swap.has(key): box.set(prop, Color(swap[key], c.a))
	for type in th.get_color_type_list():
		for name in th.get_color_list(type):
			var c := th.get_color(name, type)
			var key := c.to_html(false)
			if swap.has(key): th.set_color(name, type, Color(swap[key], c.a))
	for type in ON_PRIMARY_OUTLINED:
		if on:
			if not _p0_outline.has(type): _p0_outline[type] = th.get_constant(&"outline_size", type)
			th.set_constant(&"outline_size", type, 0)
		elif _p0_outline.has(type):
			th.set_constant(&"outline_size", type, int(_p0_outline[type]))
