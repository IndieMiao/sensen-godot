extends Control
## Block and Report in the dynamic farm's rooms (C-330; SEN-C-305 §4.3; C-327 D-819 figures 2 and 4E; Q-492 R1, R5).
## One layer over a room's HUD, fed by the room's P0Online (its `members`, `self_id`, `room`, `roster_changed`) and
## OnlineCrowd (`actors`: where each figure is), talking to the server through ParcelSafetyApi:
## - open_people(): the people pill's drawer — LOCK-30's `<place> · Layer <n>` drawer (P0PeopleDrawer) without voice:
##   the player's own row first (`You`), then the others in the order they came, each with `Block` / `Report` only
##   (R1: no Mute, no Mute all); alone, `No one else here`; `Close` under the rows.
## - pick(screen point): a tap on another player's figure opens their name card (R5) over the head and returns true
##   (the tap is the card's); anywhere else it returns false and the scene handles the tap. A tap off the card closes it.
## - Block asks first (`Block <name>?`, `You won't see each other.` / `They won't be told.`, Block in red / Cancel; Cancel
##   or the scrim goes back to where it was asked). Block sends at once, its key showing the dots; kept, the server takes
##   the two out of each other's room (the row goes with the roster's `left`) and `Blocked <name>` shows; refused or
##   lost, `Didn't go through · try again` and nothing changes. Unblock is only in Settings › Blocked players (the two
##   no longer see each other).
## - Report opens the reason drawer (report_drawer.gd); sent, `Report sent` (the drawer closes, back to where it was
##   asked); already sent for this person this launch or within 24 h by the server, `You already reported this` (no
##   drawer the second time); the day's reports used up (the server's limit), `Report limit reached · try tomorrow` and
##   the drawer closes as when sent (C-330#29); any other failure keeps the drawer and its reason (`Didn't go through ·
##   try again`).
## Leaving the room (close()) drops the drawers, the cards and any reason chosen but not sent. Every text is C-327#33's
## final copy (C-45).
## C-530 (SEN-C-515 D-1388 4D / 5A): the room's chat drawer opens in this layer's stack too. A long press on another's
## line there reports them with that line: start_report(peer, lines, back) puts the person's latest lines under
## `Attach messages` (the pressed one ticked) and `Offensive chat` among the reasons, and goes `back` to the chat once the
## report is sent or closed. A Block kept says `blocked` (the chat hides that person's lines).

## C-530: a Block the server kept (the chat hides the person's lines at once).
signal blocked(peer: int, handle: String)

const PeopleDrawer := preload("res://scenes/p0/panels/p0_people_drawer.gd")
const Confirm := preload("res://scenes/p0/panels/p0_home_move_confirm.gd")
const ReportDrawer := preload("res://scenes/dynamic_farm/report_drawer.gd")
const NameCard := preload("res://scenes/dynamic_farm/name_card.gd")
const P0Names := preload("res://modules/p0/p0_names.gd")

const BLOCK_TITLE := "Block %s?"
const BLOCK_BODY := "You won't see each other.\nThey won't be told."
const BLOCKED := "Blocked %s"
const FAILED := "Didn't go through · try again"
const REPORT_SENT := "Report sent"
const REPORT_ALREADY := "You already reported this"
const REPORT_LIMIT := "Report limit reached · try tomorrow"   # C-330#29 (C-45)
const _BLOCK_TITLE_W := 294.0   # the confirm card's 328 less its 16 + 1 each side (as P0Ui's)
## A figure under a tap: within this far of its body's line on screen (px), from a little over its head to its feet.
const PICK_HALF_W := 28.0
const HEAD_Y := 1.8       # metres over the feet where the name card's tail points
const _HEAD_GAP := 6.0    # over the head's top on screen (C-W6's 6)
const _REPORTED_MS := 24 * 60 * 60 * 1000

## The room: P0Online (members, self_id, room, roster_changed, crowd).
var online: Node
var api: RefCounted
## The place as the drawer's title names it (`Aquatic Park`, `Washington Square`).
var place := ""
## C-391: a room with one layer titles its drawer whole (a visit: `Mia's farm`, C-327#33); "" for `<place> · Layer <n>`.
var title := ""
## The screen y the toasts' bottom edge sits at (under the HUD, C-327 v2 R1), until place_toast() makes them the pill.
var toast_bottom := 168.0
## C-410: the pill's top edge and the controls it stays under (place_toast()); -1 while the toasts sit at toast_bottom.
var _pill_top := -1.0
var _pill_below: Array = []
var safe_bottom := 0.0
var stack: ModalStack
var toast: ToastLayer
var people: UiDrawer
var card: Control   # the name card, when open
var card_peer := -1
var _confirm: Control
var _reporting: Control
var _busy := false
## handle → when it was reported this launch (device ms): a second Report within 24 h says so without the drawer.
var _reported := {}

func _ready() -> void:
	name = "RoomSafety"
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	stack = ModalStack.new()
	stack.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stack.closed.connect(_on_layer_closed)
	add_child(stack)
	toast = ToastLayer.new()
	add_child(toast)
	if _pill_top >= 0.0: toast.anchor_pill(_pill_top, _pill_below)
	else: toast.anchor_bottom(toast_bottom)

## C-410 (D-819 figure 2, README §2): the toasts (`Blocked Leo`, `Report sent`…) are the dark glass pill (C-402's
## ToastLayer.anchor_pill), centred, the top edge at layer-local `top`, or under `below` (e.g. the room's top bar) while
## those show. Before or after _ready.
func place_toast(top: float, below: Array = []) -> void:
	_pill_top = top
	_pill_below = below
	if toast != null: toast.anchor_pill(top, below)

## The room this layer serves (a new one after a reconnect is the same P0Online).
func setup(online_: Node, api_: RefCounted, place_: String) -> void:
	if is_instance_valid(online) and online.is_connected(&"roster_changed", _refresh):
		online.disconnect(&"roster_changed", _refresh)
	online = online_
	api = api_
	place = place_
	if is_instance_valid(online): online.connect(&"roster_changed", _refresh)

## Anything of this layer open (a drawer, a card): the scene leaves its own taps alone meanwhile.
func is_open() -> bool: return not stack.is_empty() or is_instance_valid(card)

## Leaving the room: everything closes, nothing chosen is kept.
func close() -> void:
	_close_card()
	stack.close_all()
	_confirm = null
	_reporting = null
	people = null

## Android Back: the top layer closes; false when nothing was open.
func back() -> bool:
	if is_instance_valid(card):
		_close_card()
		return true
	return stack.back()

# ---------------------------------------------------------------- rows
## The drawer's rows (P0PeopleDrawer's): the player first, then the others as the room lists them.
func rows() -> Array:
	if not is_instance_valid(online): return []
	var me := int(online.get("self_id"))
	var members: Dictionary = online.get("members")
	var out: Array = []
	if members.has(me): out.append({"peer": me, "name": shown_name(members[me]), "self": true})
	for id in members:
		if int(id) == me: continue
		out.append({"peer": int(id), "name": shown_name(members[id]), "handle": str(members[id].get("player", ""))})
	return out

## A member's name as their name tag writes it (OnlineCrowd.tag_text): their nickname, else `Traveller ab12`.
static func shown_name(member: Dictionary) -> String:
	var chosen := str(member.get("name", "")).strip_edges()
	return chosen if chosen != "" else L10n.format_text("Traveller %s", str(member.get("player", "")).substr(0, 4))

func _row(peer: int) -> Dictionary:
	for r in rows(): if int(r.peer) == peer: return r
	return {}

func _title() -> String:
	if title != "": return title
	var layer := maxi(1, int(online.get("room"))) if is_instance_valid(online) else 1
	return "%s · Layer %d" % [place, layer] if place != "" else "Layer %d" % layer

# ---------------------------------------------------------------- the people drawer
func open_people() -> void:
	if not is_instance_valid(online): return
	_close_card()
	var d: UiDrawer = PeopleDrawer.new(_title(), rows(), false)   # no voice here: Block and Report only (R1)
	d.theme = UiKit.theme()
	d.safe_bottom = safe_bottom
	d.close_requested.connect(func(): stack.close_drawer())
	d.connect(&"block_pressed", func(peer: int, on: bool): if on: confirm_block(peer))
	d.connect(&"report_pressed", func(peer: int): start_report(peer))
	stack.open_drawer(d)
	people = d

func _refresh() -> void:
	if is_instance_valid(people) and stack.drawer() == people:
		people.call("refresh", rows())
	# the person on the card left (or was taken out of view): the card goes
	if is_instance_valid(card) and _row(card_peer).is_empty(): _close_card()

func _on_layer_closed(_layer: int, content: Control) -> void:
	if content == people: people = null
	if content == _confirm: _confirm = null
	if content == _reporting: _reporting = null

# ---------------------------------------------------------------- the name card (R5)
## A tap at `screen` (viewport coordinates, as the scene's touch reads them): another player's figure under it opens
## their name card → true. With the card open, a tap off it closes it and is used up too (true).
func pick(screen: Vector2) -> bool:
	if not stack.is_empty(): return false
	var at := _to_layer(screen)
	if is_instance_valid(card):
		if not card.call("covers", at): _close_card()
		return true
	var peer := figure_at(at)
	if peer < 0: return false
	open_card(peer)
	return true

## The other player whose figure is under `at`, the one nearest the camera when several are; -1 for none.
func figure_at(at: Vector2) -> int:
	var cam := _camera()
	var crowd = online.get("crowd") if is_instance_valid(online) else null
	if cam == null or crowd == null: return -1
	var best := -1
	var best_depth := INF
	var actors: Dictionary = crowd.get("actors")
	for id in actors:
		var actor: Dictionary = actors[id]
		var r := _row(int(id))
		if not bool(actor.get("ready", false)) or r.is_empty() or bool(r.get("self", false)): continue
		var feet := _feet(crowd, int(id), actor)
		if cam.is_position_behind(feet): continue
		var f := _to_layer(cam.unproject_position(feet))
		var h := _to_layer(cam.unproject_position(_head(crowd, int(id), actor)))
		var top := minf(f.y, h.y) - 12.0
		var bottom := maxf(f.y, h.y) + 8.0
		if at.y < top or at.y > bottom: continue
		var t := clampf((at.y - h.y) / maxf(1.0, f.y - h.y), 0.0, 1.0)
		if absf(at.x - lerpf(h.x, f.x, t)) > PICK_HALF_W: continue
		var depth := cam.global_position.distance_to(feet)
		if depth < best_depth:
			best_depth = depth
			best = int(id)
	return best

func open_card(peer: int) -> void:
	var r := _row(peer)
	if r.is_empty() or bool(r.get("self", false)): return
	_close_card()
	card = NameCard.new(str(r.name))
	card.theme = UiKit.theme()
	card_peer = peer
	card.connect(&"block_pressed", func(): confirm_block(peer))
	card.connect(&"report_pressed", func(): start_report(peer))
	add_child(card)
	move_child(card, stack.get_index())   # under the drawers and cards it opens
	_place_card()

func _close_card() -> void:
	if is_instance_valid(card): card.queue_free()
	card = null
	card_peer = -1

func _process(_dt: float) -> void:
	if is_instance_valid(card): _place_card()

func _place_card() -> void:
	var cam := _camera()
	var crowd = online.get("crowd") if is_instance_valid(online) else null
	var actor: Dictionary = crowd.get("actors").get(card_peer, {}) if crowd != null else {}
	if cam == null or actor.is_empty() or cam.is_position_behind(_feet(crowd, card_peer, actor)):
		_close_card()
		return
	var head := _to_layer(cam.unproject_position(_head(crowd, card_peer, actor))) - Vector2(0, _HEAD_GAP)
	card.call("point_at", head, Rect2(Vector2(UiTokens.SPACE_PAGE, 0), size - Vector2(UiTokens.SPACE_PAGE * 2, 0)))

## Where a figure stands in the world: the crowd keeps its actors in its own (the room's) metres, on the floor or seat
## its height_of gives, as its rigs and the name tags (parcel_room_online.gd NameTags) place them (V-1320).
static func _feet(crowd: Node, id: int, actor: Dictionary) -> Vector3:
	var p: Vector3 = actor.position
	var h = crowd.get("height_of")
	if h is Callable and (h as Callable).is_valid(): p.y = float((h as Callable).call(id))
	return (crowd as Node3D).to_global(p) if crowd is Node3D else p

static func _head(crowd: Node, id: int, actor: Dictionary) -> Vector3:
	var p: Vector3 = actor.position
	var h = crowd.get("height_of")
	if h is Callable and (h as Callable).is_valid(): p.y = float((h as Callable).call(id))
	p.y += HEAD_Y
	return (crowd as Node3D).to_global(p) if crowd is Node3D else p

func _camera() -> Camera3D:
	return get_viewport().get_camera_3d() if is_inside_tree() else null

## A viewport point in this layer's coordinates (the HUD is scaled to 360 wide).
func _to_layer(p: Vector2) -> Vector2:
	return get_global_transform_with_canvas().affine_inverse() * p

# ---------------------------------------------------------------- Block
func confirm_block(peer: int) -> void:
	var r := _row(peer)
	if r.is_empty() or _busy: return
	var who := str(r.name)
	_close_card()
	var c: Control = Confirm.new()
	c.name = "BlockConfirm"
	c.theme = UiKit.theme()
	c.card.find_child("Body", true, false).text = BLOCK_BODY
	c.move.label = "Block"
	c.move.kind = UiCommandButton.Kind.DESTRUCTIVE
	c.move.sends = true
	c.cancelled.connect(func(): if not _busy: stack.close_card())
	c.move_pressed.connect(func(): _block(peer, who, c))
	stack.open_card(c, {"scrim": 0.0, "scrim_closes": false})   # its own scrim (a tap there is Cancel)
	_confirm = c
	var title := c.card.find_child("Title", true, false) as Label
	title.auto_translate_mode = Node.AUTO_TRANSLATE_MODE_DISABLED
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	title.text = P0Names.title(BLOCK_TITLE, who, title.get_theme_font(&"font"), title.get_theme_font_size(&"font_size"), _BLOCK_TITLE_W)

func _block(peer: int, who: String, c: Control) -> void:
	if _busy: return
	var handle := str(_row(peer).get("handle", ""))
	_busy = true
	c.move.phase = CommandLifecycle.State.PENDING
	var ok: bool = await api.block(peer)
	_busy = false
	if not is_inside_tree(): return
	if is_instance_valid(c) and stack.card() == c: stack.close_card()
	if ok:
		toast.show_toast(BLOCKED % who, ToastLayer.Severity.SUCCESS)
		blocked.emit(peer, handle)
	else: toast.show_toast(FAILED, ToastLayer.Severity.ERROR)

# ---------------------------------------------------------------- Report
## `lines` (C-530, from the chat): the person's latest channel lines, [{msg, text, at, on}], latest first; `back` runs
## instead of closing once the report is sent or closed (the chat opens again).
func start_report(peer: int, lines: Array = [], back := Callable()) -> void:
	var r := _row(peer)
	if r.is_empty() or _busy:
		if back.is_valid(): back.call()
		return
	var handle := str(r.get("handle", ""))
	_close_card()
	if _reported.has(handle) and _now_ms() - int(_reported[handle]) < _REPORTED_MS:
		if back.is_valid(): back.call()
		toast.show_toast(REPORT_ALREADY)
		return
	var from_people := is_instance_valid(people) and stack.drawer() == people
	var d: UiDrawer = ReportDrawer.new(str(r.name), lines)
	d.theme = UiKit.theme()
	d.safe_bottom = safe_bottom
	d.close_requested.connect(func(): if not _busy: _after_report(from_people, back))
	d.connect(&"submitted", func(reason: String): _report(peer, handle, reason, d, from_people, back))
	stack.open_drawer(d)
	_reporting = d

func _report(peer: int, handle: String, reason: String, d: UiDrawer, from_people: bool, back := Callable()) -> void:
	if _busy: return
	_busy = true
	d.call("set_pending", true)
	var attached: Array = d.call("attached")
	var said: String
	if attached.is_empty(): said = await api.report(peer, reason)
	else: said = await api.report(peer, reason, attached)
	_busy = false
	if not is_inside_tree(): return
	if is_instance_valid(d): d.call("set_pending", false)
	if said == "failed":
		toast.show_toast(FAILED, ToastLayer.Severity.ERROR)   # the drawer stays, its reason chosen (2D)
		return
	if said == "limit":   # trying again today won't help: back to where it was asked, nothing recorded
		if is_instance_valid(d) and stack.drawer() == d: _after_report(from_people, back)
		toast.show_toast(REPORT_LIMIT, ToastLayer.Severity.ERROR)
		return
	_reported[handle] = _now_ms()
	if is_instance_valid(d) and stack.drawer() == d: _after_report(from_people, back)
	toast.show_toast(REPORT_SENT if said == "sent" else REPORT_ALREADY, ToastLayer.Severity.SUCCESS if said == "sent" else ToastLayer.Severity.INFO)

## The reason drawer goes: back to the people drawer when it came from there, to the chat (`back`), else nothing open.
func _after_report(from_people: bool, back := Callable()) -> void:
	if from_people: open_people()
	elif back.is_valid():
		stack.close_drawer()
		back.call()
	else: stack.close_drawer()

func _now_ms() -> int: return int(Time.get_unix_time_from_system() * 1000.0)
