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
## C-524 (the owner's SEN-Q-834, C-515#42; SEN-C-515 D-1388 figure 2; SEN-Q-835 R4): the name card and the drawer's rows
## are “face + name + friend icon + `···`”; `Block` / `Report` moved into the `···` menu (Block in red), which opens
## under its key and closes with a tap anywhere else, Back, or a pick. The friend icon follows the server's relation
## (ParcelFriends): not friends → a request (`Friend request sent`); they asked → accept (`You and <name> are friends
## now`); asked already → grey, nothing; friends → the chat with them (C-525, chat_page.gd) over the room — after the
## age page and the terms, nothing when held back; a Block kept there says `blocked` too. While it is on its way the
## icon turns; its line shows on this layer's toast (the friends' toasts come here while the room is on top).
## SEN-C-557 (C-526): the terms card shows over the room in its own holder (_terms_layer, under the toast); Not now, Back
## or leaving the room opens nothing. SEN-C-656: the room chat's terms card (parcel_room_chat.gd asks its gate over this
## layer itself) counts as open too, so the phone button and the keys step aside under it as under the drawers.
## C-561: only while the friends show (ParcelFriends.shows(): signed in and the server's switch on, SEN-C-551) — else
## the card and the rows are as before the friend icon (face, name, `···` with Block / Report), and an open chat
## closes. A block that went through reads the friends again at once (the server drops the friendship and the
## requests with it), so the Friends page and the dots follow without waiting for the poll (D-1388 figure 5).

## C-828 (SEN-C-826 §2 / §3, the owner's SEN-Q-1329): the room chat's typing layer (parcel_room_chat.gd) goes over this
## layer; Back ends it first and it counts as open (chat_layer). From a room the friend icon's chat with a friend opens as
## the private chat drawer (chat_page.gd's drawer: the channel drawer's shell, 480 high, the room left over it), the
## public screen no longer opening any drawer; Friends' `Message` keeps the full page.

## C-530: a Block the server kept (the chat hides the person's lines at once).
signal blocked(peer: int, handle: String)

const PeopleDrawer := preload("res://scenes/p0/panels/p0_people_drawer.gd")
const Confirm := preload("res://scenes/p0/panels/p0_home_move_confirm.gd")
const ReportDrawer := preload("res://scenes/dynamic_farm/report_drawer.gd")
const NameCard := preload("res://scenes/dynamic_farm/name_card.gd")
const RoomPeopleDrawer := preload("res://scenes/dynamic_farm/room_people_drawer.gd")
const FriendUi := preload("res://scenes/dynamic_farm/friend_ui.gd")
const Friends := preload("res://modules/dynamic_farm/parcel_friends.gd")
const ChatPage := preload("res://scenes/dynamic_farm/chat_page.gd")
const TermsCard := preload("res://scenes/dynamic_farm/chat_terms_card.gd")
const P0Names := preload("res://modules/p0/p0_names.gd")
const RoomOnline := preload("res://modules/dynamic_farm/parcel_room_online.gd")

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
## C-731: a name tag takes a tap this far past its edge (layer px), as the figure's pick reaches past its head.
const TAG_SLOP := 4.0
const HEAD_Y := 1.8       # metres over the feet: the head, where the name card's tail points over the name tag
const _HEAD_GAP := 6.0    # the tail tip over the name tag's top on screen (C-W6's 6)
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
## C-524: the friends (ParcelFriends.service(); tests set their own before _ready). null: no friend icons' actions.
var friends: Node
## The `···` menu while open: {holder, menu, key, peer}.
var _menu := {}
## C-525: the chat over the room while open, and one being opened (the terms asked first).
var chat_page: Control
## C-828: the room chat (parcel_room_chat.gd) whose typing layer comes over this one; null in a room without one.
var chat_layer: Control
var _chat_opening := false
var _closings := 0   # close() counted: a chat still being opened (the terms asked) when the room is left does not open
## SEN-C-557: the terms card's holder (under the toast) while the chat waits on the chat terms.
var _terms_layer: Control
## C-565 (SEN-C-515 D-1388 2A): the room's name tags (parcel_room_online.gd NameTags, the host's): the card's tail tip
## goes over its figure's tag, so the tag shows under the card. null: over where a tag would be.
var tags: Control
## C-565 (2B): the host's other toasts in the same place (the farm's visit notice): they too make way for the card.
var other_toasts: Array = []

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
	if friends == null: friends = Friends.service()
	if friends != null:
		friends.changed.connect(_friends_changed)
		friends.push_sink(toast)
		friends.refresh()

func _exit_tree() -> void:
	if friends != null: friends.pop_sink(toast)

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
func is_open() -> bool:
	return not stack.is_empty() or is_instance_valid(card) or not _menu.is_empty() or is_instance_valid(chat_page) \
		or is_instance_valid(_terms_layer) or terms_card_open() or chat_typing()

## C-828: the room chat's typing layer is up over the room.
func chat_typing() -> bool:
	return is_instance_valid(chat_layer) and bool(chat_layer.get("typing"))

## SEN-C-656: the room chat's terms card up over this layer (ParcelChatTerms.ensure(self) puts it here, not in _terms_layer).
func terms_card_open() -> bool:
	for c in get_children():
		if c is TermsCard and not c.is_queued_for_deletion(): return true
	return false

## Leaving the room: everything closes, nothing chosen is kept.
func close() -> void:
	_closings += 1
	close_menu()
	_drop_terms_layer()
	_close_chat()
	_close_card()
	if is_instance_valid(chat_layer): chat_layer.call("end_typing")
	stack.close_all()
	_confirm = null
	_reporting = null
	people = null

## Android Back: the top layer closes; false when nothing was open.
func back() -> bool:
	if not _menu.is_empty():
		close_menu()
		return true
	if is_instance_valid(_terms_layer):   # the terms card: Not now
		_drop_terms_layer()
		return true
	if is_instance_valid(chat_page):
		chat_page.call("back")
		return true
	if is_instance_valid(card):
		_close_card()
		return true
	if stack.is_empty() and is_instance_valid(chat_layer) and bool(chat_layer.call("back")): return true   # C-828: typing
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
		var handle := str(members[id].get("player", ""))
		out.append({"peer": int(id), "name": shown_name(members[id]), "handle": handle,
			"friend": friends.relation(handle) if friends != null else "none",
			"busy": friends != null and friends.pending(handle), "friend_icon": friends_shown()})
	if members.has(me): out[0]["handle"] = str(members[me].get("player", ""))
	return out

## C-561: whether the friend icons show (the friends on for this player and this server).
func friends_shown() -> bool: return friends != null and friends.shows()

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
	var d: UiDrawer = RoomPeopleDrawer.new(_title(), rows())   # no voice here; Block and Report in `···` (R1, C-524)
	d.theme = UiKit.theme()
	d.safe_bottom = safe_bottom
	d.close_requested.connect(func(): stack.close_drawer())
	d.connect(&"friend_pressed", func(peer: int): press_friend(peer))
	d.connect(&"more_pressed", func(peer: int, key: Control): open_menu(peer, key))
	stack.open_drawer(d)
	people = d

func _refresh() -> void:
	if is_instance_valid(people) and stack.drawer() == people:
		if not _menu.is_empty() and is_instance_valid(_menu.key) and people.is_ancestor_of(_menu.key): close_menu()
		people.call("refresh", rows())
	# the person on the card left (or was taken out of view): the card goes
	if is_instance_valid(card) and _row(card_peer).is_empty(): _close_card()
	if not _menu.is_empty() and _row(int(_menu.peer)).is_empty(): close_menu()

## The friends' lists changed (an answer, a read): the icons follow, nothing is rebuilt.
func _friends_changed() -> void:
	if is_instance_valid(people) and stack.drawer() == people: people.call("update_friends", rows())
	if is_instance_valid(card):
		var r := _row(card_peer)
		if not r.is_empty():
			card.call("set_friend", str(r.friend), bool(r.busy))
			card.call("set_friend_shown", bool(r.friend_icon))
	if not friends_shown():
		_drop_terms_layer()   # the terms card over the room goes too
		_close_chat()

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

## The other player under `at`: C-731, whose name tag is there (tag_at), else whose figure is, the one nearest the camera
## when several are; -1 for none.
func figure_at(at: Vector2) -> int:
	var named := tag_at(at)
	return named if named >= 0 else int(_figure_hit(at).id)

## C-731 (SEN-C-532#89 B): whether a tap at `screen` (viewport coordinates) is on another player before the player's own
## figure, whose feet are `own_depth` from the camera: on their name tag, or on their figure standing nearer the camera.
## The room asks before opening its emote ring; false while a drawer or card of this layer is up.
func other_first(screen: Vector2, own_depth: float) -> bool:
	if not stack.is_empty() or is_instance_valid(card): return false
	var at := _to_layer(screen)
	if tag_at(at) >= 0: return true
	var hit := _figure_hit(at)
	return int(hit.id) >= 0 and float(hit.depth) < own_depth

## C-731: the other player whose name tag (the host's NameTags) is under `at` (this layer's coordinates), grown by
## TAG_SLOP; the one drawn on top when tags overlap (NameTags draws the nearer over the further). -1 for none.
func tag_at(at: Vector2) -> int:
	if not is_instance_valid(tags): return -1
	var shown = tags.get("tags")
	if not (shown is Dictionary): return -1
	var best := -1
	var best_index := -1
	var to_here := get_global_transform().affine_inverse()
	for id in shown:
		var t: Control = shown[id]
		if not is_instance_valid(t) or not t.is_visible_in_tree() or t.size.y <= 0.0: continue
		if not (to_here * t.get_global_rect()).grow(TAG_SLOP).has_point(at): continue
		var r := _row(int(id))
		if r.is_empty() or bool(r.get("self", false)): continue
		if t.get_index() > best_index:
			best_index = t.get_index()
			best = int(id)
	return best

## The other player whose figure is under `at` and how far its feet are from the camera: {id (-1 for none), depth}.
func _figure_hit(at: Vector2) -> Dictionary:
	var cam := _camera()
	var crowd = online.get("crowd") if is_instance_valid(online) else null
	if cam == null or crowd == null: return {id = -1, depth = INF}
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
	return {id = best, depth = best_depth}

func open_card(peer: int) -> void:
	var r := _row(peer)
	if r.is_empty() or bool(r.get("self", false)): return
	_close_card()
	card = NameCard.new(str(r.name), str(r.get("handle", "")), str(r.get("friend", "none")))
	card.theme = UiKit.theme()
	card.call("set_friend", str(r.get("friend", "none")), bool(r.get("busy", false)))
	card.call("set_friend_shown", bool(r.get("friend_icon", false)))
	card_peer = peer
	card.connect(&"friend_pressed", func(): press_friend(peer))
	card.connect(&"more_pressed", func(): open_menu(peer, card.get("more")))
	card.connect(&"block_pressed", func(): confirm_block(peer))   # the `···` menu's rows, as picked
	card.connect(&"report_pressed", func(): start_report(peer))
	add_child(card)
	move_child(card, stack.get_index())   # under the drawers and cards it opens
	_place_card()
	_toasts_clear_of([card])

## C-565 (D-1388 2B): the room's toasts stay in their place under the top bar, over the card; only a card reaching up
## into that place (its figure near the top bar) pushes them under it, so they never cover its name or friend icon.
func _toasts_clear_of(controls: Array) -> void:
	for t in [toast] + other_toasts:
		if is_instance_valid(t) and t.has_method(&"keep_clear_of"): t.call("keep_clear_of", controls)

func _close_card() -> void:
	if not _menu.is_empty() and is_instance_valid(card) and is_instance_valid(_menu.key) and card.is_ancestor_of(_menu.key): close_menu()
	if is_instance_valid(card):
		card.queue_free()
		_toasts_clear_of([])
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
	card.call("point_at", card_tip(_to_layer(cam.unproject_position(_head(crowd, card_peer, actor)))),
		Rect2(Vector2(UiTokens.SPACE_PAGE, 0), size - Vector2(UiTokens.SPACE_PAGE * 2, 0)))

## C-565 (SEN-C-515 D-1388 2A): where the card's tail tip goes for the figure whose head is at `head` (this layer's
## coordinates): _HEAD_GAP over the top of its name tag, centred on the tag, so the name shows between the tail and the
## head; with no tag of it showing, as high over the head as a tag would reach.
func card_tip(head: Vector2) -> Vector2:
	var tag: Control = tags.call("tag", card_peer) if is_instance_valid(tags) else null
	if tag != null and tag.is_visible_in_tree() and tag.size.y > 0.0:
		var r := get_global_transform().affine_inverse() * tag.get_global_rect()
		return Vector2(r.get_center().x, r.position.y - _HEAD_GAP)
	return head - Vector2(0, RoomOnline.NameTags.ABOVE + RoomOnline.NameTags.TAG_H + _HEAD_GAP)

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

# ---------------------------------------------------------------- the friend icon and `···` (C-524)
## The friend icon of `peer` (the card's or a drawer row's): by the relation the server gave.
func press_friend(peer: int) -> void:
	var r := _row(peer)
	if r.is_empty() or bool(r.get("self", false)) or not friends_shown() or bool(r.get("busy", false)): return
	var handle := str(r.get("handle", ""))
	match str(r.get("friend", "none")):
		"none": friends.add(peer, handle, str(r.name))
		"incoming": friends.accept(handle)
		"friend": open_chat(peer)
	_friends_changed()

## The `···` menu of `peer` under `key` (its right edges lined up), over everything of this layer; a tap off it closes it.
func open_menu(peer: int, key: Control) -> void:
	close_menu()
	if _row(peer).is_empty() or not is_instance_valid(key): return
	var holder := Control.new()
	holder.name = "MenuHolder"
	holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_STOP
	holder.gui_input.connect(func(e: InputEvent): if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed: close_menu())
	add_child(holder)
	var menu: Control = FriendUi.Menu.new([{"id": "block", "text": "Block"}, {"id": "report", "text": "Report"}])
	menu.theme = UiKit.theme()
	holder.add_child(menu)
	menu.connect(&"picked", func(id: String):
		close_menu()
		if id == "block": confirm_block(peer)
		else: start_report(peer))
	_menu = {"holder": holder, "menu": menu, "key": key, "peer": peer}
	if key.has_method("set_open"): key.set("open", true)
	_place_menu.call_deferred()

func _place_menu() -> void:
	if _menu.is_empty() or not is_instance_valid(_menu.key): return
	var menu: Control = _menu.menu
	var s := menu.get_combined_minimum_size()
	var at := _to_layer(_menu.key.get_global_transform_with_canvas() * Vector2.ZERO)
	var key_size: Vector2 = _menu.key.size
	# a drawer row's: beside the key, to its left, from its top (2G); the card's: under it (2E)
	var beside: bool = is_instance_valid(people) and people.is_ancestor_of(_menu.key)
	var x := clampf(at.x - s.x if beside else at.x + key_size.x - s.x, UiTokens.SPACE_PAGE, maxf(UiTokens.SPACE_PAGE, size.x - UiTokens.SPACE_PAGE - s.x))
	var y := at.y if beside else at.y + key_size.y
	if y + s.y > size.y - safe_bottom - UiTokens.SPACE_PAGE: y = at.y + key_size.y - s.y if beside else at.y - s.y   # no room under it
	menu.position = Vector2(x, y)
	menu.size = s

func menu_open() -> bool: return not _menu.is_empty()
func menu_node() -> Control: return _menu.get("menu") if not _menu.is_empty() else null

func close_menu() -> void:
	if _menu.is_empty(): return
	if is_instance_valid(_menu.key) and _menu.key.has_method("set_open"): _menu.key.set("open", false)
	if is_instance_valid(_menu.holder): _menu.holder.queue_free()
	_menu = {}

## The chat with a friend in this room (their friend icon), over the room; ‹ and Back close it. The terms card, when
## asked, shows in its own holder under the toast (SEN-C-557): Back drops it (Not now).
func open_chat(peer: int) -> void:
	var r := _row(peer)
	if not friends_shown() or r.is_empty() or friends == null or _chat_opening or is_instance_valid(chat_page) or is_instance_valid(_terms_layer): return
	_close_card()
	close_menu()
	var layer := Control.new()
	layer.name = "ChatTerms"
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)
	move_child(toast, -1)
	_terms_layer = layer
	_chat_opening = true
	var closings := _closings
	# C-828 (§3): the room's private chat is the drawer; typing in the room ends first (its words kept)
	if is_instance_valid(chat_layer): chat_layer.call("end_typing")
	var page: Control = await ChatPage.open_over(self, friends, str(r.get("handle", "")), _safe_top(), safe_bottom, toast, layer, true)
	_chat_opening = false
	if layer == _terms_layer: _drop_terms_layer()
	if page == null: return
	if not friends_shown():
		page.queue_free()
		return
	if closings != _closings:
		page.queue_free()
		return
	chat_page = page
	page.connect(&"closed", _close_chat)
	# by handle only: the peer id may be someone else's by now
	page.connect(&"blocked", func(handle: String): blocked.emit(-1, handle))

func _close_chat() -> void:
	if is_instance_valid(chat_page): chat_page.queue_free()
	chat_page = null

## Out of the tree at once: a terms card still up answers Not now.
func _drop_terms_layer() -> void:
	var layer := _terms_layer
	_terms_layer = null
	if not is_instance_valid(layer): return
	if layer.get_parent() != null: layer.get_parent().remove_child(layer)
	layer.queue_free()

func _safe_top() -> float:
	if not is_inside_tree() or not (OS.has_feature("android") or OS.has_feature("ios")): return 0.0
	return UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(),
		get_viewport().get_visible_rect().size, 0.0).y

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
	ChatPage.ChatFont.fit_name(title, who)   # C-888: before it is measured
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
		if friends != null: friends.refresh()   # C-561: the friendship and requests went with the block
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
