extends Control
## Profile, Settings and the dressing room in the dynamic farm. C-128 (0.4.4) wired the main farm's pages back in;
## C-108 (0.4.5) gives the profile and the dressing room the owner-approved v3 design (C-85 pages ① and ②, Q-124).
## Opened over the map from its account chip (C-293; its profile key until then), or over the parcel from the top bar's
## HUD avatar (C-H1; ①'s new entry):
## the full-screen profile (ParcelProfilePage) — its gear opens Settings (P0SettingsPage, as before), `Edit look ›` the
## dressing room, whose Done saves the outfit (Avatar.save_outfit) that the parcel's player and the profile follow.
## Only what applies here shows:
## - the profile: the name, and `My farm` with the home's card when there is a home (`home`: its name, status line and
##   what a tap does); no collections or voice (no such data in the dynamic farm; ①-D ⑦). SEN-C-754 (LOCK-22 review,
##   SEN-Q-1231 / 1232): with a home, a `My parcels` row and, from the home's save (`home.farm`), the skills;
## - Settings with Privacy — signed in, the `Farm visits` switch (C-392: on by default, sent at once, back and
##   `Didn't go through · try again` when it does not go through) then `Blocked players ›` with how many once read
##   (C-330; LOCK-22's Blocked list, P0's BP1–BP3 page): the people this account blocked in a room, each with `Unblock`
##   (at once, no card: the row goes; a failure puts it back with `Didn't go through · try again`); the only place a
##   block is lifted, the two never seeing each other in a room — and Legal — Privacy Policy (C-242; its page up,
##   C-255), Licenses (and Map data's `Share anonymous map
##   usage`, the map SDK's own switch) and the installed package's version; no Test options, Language or Notifications.
##   Signed in, the Danger row `Delete account ›` (no line under it) at the foot (C-243; Google Play asks for deletion in
##   the app): it opens the account panel's delete step (the v3 look, in English; the password for an account that has
##   one), whose `Keep my account` / ✕ go back to Settings and delete nothing. Deleted, the pages close and
##   `account_deleted` comes: the host shows the sign-in panel, as after Sign out. Since C-293 (the owner's ④ on
##   SEN-C-277#2) the outlined `Sign out` is the last thing on the page, 12 under Delete account: it asks first, over
##   Settings (P0's ACC-SIGNOUT card, with the map's former question SIGN_OUT_ASK and no second line; Cancel, the scrim
##   and Back keep the account), then revokes this phone's token; signed out, the pages close and `signed_out` comes:
##   the host shows the sign-in panel. Sign in stays on the map's account chip.
## C-677 (C-85 ③, the owner's SEN-Q-124): Settings and the pages under it (Blocked players, Licenses, a licence's text,
## Map data) in the v3 page type (P0SettingsPage `paper`): cream paper, the profile's top bar (white back disc and the
## name tag), white radius-16 lists of 48 rows; the same rows, words, order and actions as before.
## C-689 (SEN-C-675 ③): General's second row, after `Reduce motion`, is the `Sound` slider (sound_row).
## SEN-C-814: its third, under `Sound`, the `Music` slider (music_row): the background music's own bus (MusicBus).
## English only (C-82#48): the dynamic farm keeps Journey's 中文 table loaded, so the locale is English while these pages
## are open and comes back when they close.
## ‹ and Android Back (back()) close the page on top, the profile last; `closed` then.
## C-524 (the owner's SEN-Q-835 R1, R2; SEN-C-515 D-1388 1B–1E): signed in, the profile's `Friends` row (with the number
## of requests received, as ParcelFriends has it, kept up to date while the page shows) opens the Friends page
## (friends_page.gd) on top; its ‹ and Back come back to the profile. The friends' lines show on these pages' toast.
## C-561: the row shows only while the friends show (ParcelFriends.shows(): the server's switch on, SEN-C-551); the
## server saying it has none hides it and closes an open Friends page, quietly.
## SEN-C-557 (C-526): only once this account has agreed to the chat terms — the first time the terms card shows over the
## profile (ParcelFriends.agree_to_chat); Not now or Back stays on the profile.
## C-211 (C-185 MS-21): opened with `fade` (over the parcel, from the HUD avatar) the pages fade in over the farm
## (`motion/duration/quick`, 160, standard) and fade out again on close (160, exit; `closed` comes at once, the pages go
## when faded). The same with 减少动效: MS-21 is a fade already.
signal closed
## The account was deleted from Settings › Delete account (C-243); the pages have closed (`closed` came first).
signal account_deleted
## Settings › Sign out signed this phone out (C-293); the pages have closed (`closed` came first).
signal signed_out

const DRESS := "res://scenes/dressing_room/dressing_room.tscn"
## Loaded at run time: the panel uses the Net autoload.
const ACCOUNT_PANEL := "res://scenes/account/account_panel.gd"
const SignOutCard := preload("res://scenes/p0/account/p0_acc_sign_out.gd")
const SafetyApi := preload("res://modules/dynamic_farm/parcel_safety_api.gd")
const VisitsApi := preload("res://modules/dynamic_farm/parcel_visits_api.gd")
## C-392 (SEN-C-327 D-819 5A / 5B; C-327#33): the Privacy group's first row, signed in.
const FARM_VISITS := "Farm visits"
const SOUND := "Sound"   # C-689: PM's wording by SEN-C-45 (C-689#7)
const MUSIC := "Music"   # SEN-C-814: the word C-689#7 kept for the music's slider (by SEN-C-45)
const RoomSafety := preload("res://scenes/dynamic_farm/room_safety.gd")
const Friends := preload("res://modules/dynamic_farm/parcel_friends.gd")
## SEN-C-754: the profile's skill cards from the home's save.
const ParcelSkills := preload("res://modules/dynamic_farm/parcel_skills.gd")
const ParcelFarm := preload("res://modules/dynamic_farm/parcel_farm.gd")
const ParcelRulesSource := preload("res://modules/dynamic_farm/parcel_rules_source.gd")
const FriendsPage := preload("res://scenes/dynamic_farm/friends_page.gd")
## SEN-C-542 (D-1453 2F): a voice team invitation's card shows under these pages' header (y 88) while they are up.
const VoiceTeam := preload("res://modules/dynamic_farm/parcel_voice_team.gd")
## The question before Sign out, as the map's account chip asked it until C-293 (C-110).
const SIGN_OUT_ASK := "Sign out on this phone?"
## C-242: the dynamic farm's own Privacy Policy (docs/legal/dynamic-farm-privacy.md), not the Gensen app's (P0Legal). Legal's
## `Privacy Policy ›` opens it in the system browser. The row shows only once the page is up: PRIVACY_LIVE was false until
## it was; up 11-28 09:12Z (C-203#91, the owner's release in H-142), so true (C-255).
const PRIVACY_URL := "https://gensen.app/privacy-dynamic-farm"
const PRIVACY_LIVE := true
static func privacy_url(live := PRIVACY_LIVE) -> String: return PRIVACY_URL if live else ""

## The pages open, the profile first; only the top one shows.
var pages: Array[Control] = []
## The map's centre and zoom (lat, lng, zoom), for Map data's `Improve this map`.
var map_view := Vector3.ZERO
## The player's home for `My farm`: {name, status?, ready?, pressed: Callable}; {} hides the block (no home yet).
var home := {}
## MS-21: fade in when opened, fade out when closed.
var fade := false
## Settings' Privacy Policy address; "" leaves the row out (the page not up yet).
var privacy := privacy_url()
var _locale := ""
var _closing := false
## The account panel's delete step over Settings, while it is open.
var _delete_panel: CanvasLayer
## The Sign out question over Settings while it is open (C-293), and whether its Sign out is being sent.
var _sign_out_card: Control
var _signing_out := false
## C-330: Blocks and the Blocked list (ParcelSafetyApi); null builds one on Net's client while signed in.
var safety: RefCounted
var _blocked: Array = []        # [{handle, name}] as last read, the server's order
var _blocked_read := false      # read once at least: before that the row has no number and the page no `No one blocked`
var _blocked_failed := false    # the last read failed and none came before: the page's empty state and Retry
var _unblocks := 0              # Unblocks sent and answered: a read overlapping one is dropped (it may hold them)
var _toast: ToastLayer
## C-392: the `Farm visits` switch's server (ParcelVisitsApi; null builds one on Net's client while signed in), its value
## as last read or kept (on until read: the server's default), whether a change is on its way, and the row showing it.
var visits_api: RefCounted
var _allow_visits := true
var _visits_read := false
var _visits_sending := false
var _visits_toggle: UiSettingRow
## C-524: the friends (ParcelFriends.service(); tests set their own before _ready).
var friends: Node
## SEN-C-557: the terms card's holder (under the toast) while the Friends page waits on the chat terms.
var _terms_layer: Control

static func open(parent: Node, map_view_ := Vector3.ZERO, home_ := {}, fade_ := false) -> Control:
	var profile: Control = load("res://scenes/dynamic_farm/parcel_profile.gd").new()
	profile.map_view = map_view_
	profile.home = home_
	profile.fade = fade_
	parent.add_child(profile)
	return profile

func _ready() -> void:
	name = "ParcelProfile"
	theme = UiKit.theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_locale = TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	if friends == null and signed_in(): friends = Friends.service()
	if friends != null:
		friends.changed.connect(_friends_changed)
		toast()   # the friends' lines show over these pages
		friends.refresh()
		var team := VoiceTeam.service()
		if team != null: team.push_host(self, func() -> float: return P0SettingsPage.header_bottom(_safe_top()))
	open_profile()
	if fade:
		modulate.a = 0.0
		UiMotion.tween(self, UiTokens.MOTION_EASING_STANDARD).tween_property(self, "modulate:a", 1.0,
			UiMotion.secs(UiTokens.MOTION_DURATION_QUICK_MS))

func _exit_tree() -> void:
	if friends != null and is_instance_valid(_toast): friends.pop_sink(_toast)
	var team := VoiceTeam.service() if friends != null else null
	if team != null: team.pop_host(self)
	if not _locale.is_empty(): TranslationServer.set_locale(_locale)
	_locale = ""

func top() -> Control:
	return pages.back() if not pages.is_empty() else null

func _push(page: Control) -> void:
	if not pages.is_empty(): pages.back().hide()
	pages.append(page)
	add_child(page)
	if is_instance_valid(_toast): move_child(_toast, -1)

## The page on top goes and the one under it shows again; the profile going closes everything. The delete step over
## Settings goes first (as its ✕: nothing is deleted), unless a delete is in flight.
func back() -> void:
	if is_instance_valid(_delete_panel):
		_delete_panel.dismiss()
		return
	if is_instance_valid(_sign_out_card):
		_cancel_sign_out()
		return
	if is_instance_valid(_terms_layer):   # the terms card: Not now
		_drop_terms_layer()
		return
	if top() is FriendsPage:
		top().back()   # its menu or question first; then it closes (_close_friends)
		return
	if pages.is_empty(): return
	_drop(pages.pop_back())
	if pages.is_empty(): close()
	else: pages.back().show()

## Out of the tree at once, not at the frame's end: a page going no longer hears the map waking under it.
func _drop(page: Control) -> void:
	remove_child(page)
	page.queue_free()

func close() -> void:
	if is_queued_for_deletion() or _closing: return
	_closing = true
	if not fade or not is_inside_tree():
		queue_free()
		closed.emit()
		return
	# MS-21: whatever is under it takes touches again at once; the pages fade away on top.
	propagate_call(&"set_mouse_filter", [Control.MOUSE_FILTER_IGNORE])
	closed.emit()
	var tw := UiMotion.tween(self, UiTokens.MOTION_EASING_EXIT)
	tw.tween_property(self, "modulate:a", 0.0, UiMotion.secs(UiTokens.MOTION_DURATION_QUICK_MS))
	tw.tween_callback(queue_free)

## Closed (or closing): `closed` has come, the pages may still be fading out.
func is_closing() -> bool: return _closing or is_queued_for_deletion()

## The profile: the signed-in account's name (`You` without one), the home's card, `Look saved` back from the dressing
## room's Done. The farm card goes home: the caller's `pressed` once these pages have closed.
func open_profile(look_saved := false) -> ParcelProfilePage:
	var page := ParcelProfilePage.new(profile_view(), _safe_top(), _safe_bottom())
	page.back_pressed.connect(back)
	page.settings_pressed.connect(open_settings)
	page.edit_look_pressed.connect(edit_look)
	page.farm_pressed.connect(_go_home)
	page.friends_pressed.connect(open_friends)
	_push(page)
	if look_saved: page.show_look_saved()
	_time_figure(page)
	return page

## The Friends page over the profile (C-524, 1C); it reads the lists again as it opens. The chat terms first
## (SEN-C-557): not agreed, their card over the profile, and only Continue goes on to the page (null otherwise).
func open_friends() -> Control:
	if friends == null or not friends.shows() or is_instance_valid(_terms_layer) or top() is FriendsPage: return null
	var layer := Control.new()
	layer.name = "ChatTerms"
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)
	var toast_ := toast()   # over the card: a failed read or post shows
	_terms_layer = layer
	var ok: bool = await friends.agree_to_chat(layer, toast_)
	if not is_instance_valid(layer) or layer.is_queued_for_deletion() or not layer.is_inside_tree(): return null   # Back, or closed
	_drop_terms_layer()
	if not ok or is_closing() or not friends.shows() or not (top() is ParcelProfilePage): return null
	var page: Control = FriendsPage.new(friends, _safe_top(), _safe_bottom())
	page.connect(&"closed", _close_friends.bind(page))
	_push(page)
	return page

## Out of the tree at once: a terms card still up answers Not now.
func _drop_terms_layer() -> void:
	var layer := _terms_layer
	_terms_layer = null
	if not is_instance_valid(layer): return
	remove_child(layer)
	layer.queue_free()

func _close_friends(page: Control) -> void:
	if top() != page: return
	_drop(pages.pop_back())
	if not pages.is_empty(): pages.back().show()

func _friends_changed() -> void:
	var on: bool = friends.shows()
	for p in pages:
		if p is ParcelProfilePage:
			(p as ParcelProfilePage).set_friends_count(friends.unread())
			(p as ParcelProfilePage).set_friends_shown(on)
	if not on and is_instance_valid(_terms_layer): _drop_terms_layer()   # the terms card over the profile goes too
	if not on and top() is FriendsPage: _close_friends(top())

func _go_home() -> void:
	var go: Callable = home.get("pressed", Callable())
	close()
	if go.is_valid(): go.call()

## How long the figure took to show after the profile opened, for the QA log (C-133): `PARCEL_PROFILE_FIGURE {"ms":…}`.
func _time_figure(page: ParcelProfilePage) -> void:
	var rig: AvatarRig = page.preview.rig if page.preview != null else null
	if rig == null: return
	var start := Time.get_ticks_msec()
	var report := func(_config = null): print("PARCEL_PROFILE_FIGURE ", JSON.stringify({"ms": Time.get_ticks_msec() - start}))
	if rig.is_busy(): rig.config_applied.connect(report, CONNECT_ONE_SHOT)
	else: report.call()

func profile_view() -> Dictionary:
	var net := get_node_or_null("/root/Net")
	var name := ""
	if net != null and net.account.signed_in(): name = net.account.display_name
	var shown := {"profile": {"name": name}}
	if friends != null: shown["friends"] = {"count": friends.unread(), "on": friends.shows()}
	if not home.is_empty():
		shown["home"] = {"name": str(home.get("name", "")), "status": str(home.get("status", "")), "ready": bool(home.get("ready", false))}
		# SEN-C-754 (LOCK-22 review, SEN-Q-1231 / 1232): `My parcels` (one parcel for now) and the skills from the home's save.
		shown["parcels"] = {"count": 1}
		var farm = home.get("farm")
		if farm is Dictionary and not farm.is_empty():
			shown["skills"] = ParcelSkills.cards(ParcelFarm.rules(), ParcelRulesSource.raw(), farm)
	return shown

## `Blocked players` carries its count once the list has been read this launch (the Blocked page reads it), `›` alone
## before (P0's BP1 unread state): opening Settings does not ask for the list. C-392: signed in, Privacy starts with the
## `Farm visits` switch (visits_row), read the first time Settings opens. C-678: a `General` group with `Reduce motion`
## (reduce_motion_row), signed in or not.
func open_settings() -> P0SettingsPage:
	var blocked := P0SettingsPage.BLOCKED_NONE
	if signed_in(): blocked = _blocked.size() if _blocked_read else P0SettingsPage.BLOCKED_UNREAD
	var page := P0SettingsPage.settings(version_line(), _safe_top(), _safe_bottom(), {}, "", blocked,
		false, "", privacy, "", "", "", false, [visits_row()] if signed_in() else [], true, [reduce_motion_row(), sound_row(), music_row()])
	if signed_in(): page.add_account_foot() # `Delete account ›` alone (C-243#9), then Sign out, the last (C-293)
	page.back_pressed.connect(back)
	page.open_pressed.connect(func(what: String):
		if what == "licenses": open_licenses()
		elif what == "privacy" and privacy != "": ExternalLink.open(privacy)
		elif what == "blocked_players": open_blocked_players()
		elif what == "delete_account": open_delete_account()
		elif what == "sign_out": confirm_sign_out())
	_push(page)
	return page

## Settings › Blocked players (C-330): the rows as last read (`Traveller ab12` for one with no name), `No one blocked`
## once read and empty, the empty state and Retry when never read; read again as it opens. `read` false: drawn again.
func open_blocked_players(read := true) -> P0SettingsPage:
	var page := P0SettingsPage.blocked_players(_blocked.map(func(r): return {"handle": r.handle,
		"name": RoomSafety.shown_name({"name": r.name, "player": r.handle})}), _safe_top(), _safe_bottom(),
		"ok" if _blocked_read else ("failed" if _blocked_failed else "reading"), true)
	page.back_pressed.connect(func():
		back()
		var under := top()
		if under is P0SettingsPage and (under as P0SettingsPage).kind == P0SettingsPage.Kind.SETTINGS:
			_redraw(under, open_settings))   # the count as it is now
	page.open_pressed.connect(func(what: String):
		if what == "retry":   # Retry only when tapped
			_blocked_failed = false
			_redraw(page, open_blocked_players)
		else: _unblock(what, page))
	_push(page)
	if read: _read_blocked(func(_list_changed: bool): _redraw(page, open_blocked_players.bind(false)))
	return page

## Settings › General › `Reduce motion` (C-678; C-85 ③, the owner's SEN-Q-124; C-84 §5): this device's 减少动效, off
## by default. A tap takes effect at once — every motion started from then on is its 120 ms fade — and is kept for the
## next start (UiMotion.set_reduced); no Save, no note.
const REDUCE_MOTION := "Reduce motion"
func reduce_motion_row() -> UiSettingRow:
	var row := UiSettingRow.new(UiSettingRow.Kind.TOGGLE, REDUCE_MOTION)
	row.name = "ReduceMotion"
	row.on = UiMotion.reduced
	row.toggled.connect(func(on: bool): UiMotion.set_reduced(on))
	return row

# ---------------------------------------------------------------- Sound (C-689)
## Settings › General › `Sound` (SEN-C-675 ③): the SFX bus's volume, 80 by default, signed in or not. A drag
## changes what is heard at once; letting go keeps it on this phone (SfxBus), for the next launch. Left end: silent.
func sound_row() -> UiSettingRow:
	var row := UiSettingRow.new(UiSettingRow.Kind.SLIDER, SOUND)
	row.name = "Sound"
	row.level = SfxBus.percent()
	row.slid.connect(func(level: int): SfxBus.set_percent(level, false))
	row.slid_done.connect(func(level: int): SfxBus.set_percent(level))
	return row

## Settings › General › `Music` (SEN-C-814): the Music bus's volume, as `Sound` is the sounds' — 80 by default, a drag
## heard at once, letting go keeps it on this phone (MusicBus), the left end silent. The two sliders never move each other.
func music_row() -> UiSettingRow:
	var row := UiSettingRow.new(UiSettingRow.Kind.SLIDER, MUSIC)
	row.name = "Music"
	row.level = MusicBus.percent()
	row.slid.connect(func(level: int): MusicBus.set_percent(level, false))
	row.slid_done.connect(func(level: int): MusicBus.set_percent(level))
	return row

# ---------------------------------------------------------------- Farm visits (C-392)
## Settings › Privacy › `Farm visits` (D-819 5A / 5B): on means anyone may visit the farm (the server's default). The
## switch shows the value as last read or kept; the first time Settings opens it is read, the switch waiting (half
## opacity, no tap) until it comes (a failed read leaves it as it was). A tap sends the change at once, no Save: the
## switch shows its new side at half opacity until the server answers; kept, it stays (turned off, the server sends anyone
## visiting back to the map, C-390); refused or lost, it goes back and `Didn't go through · try again` shows.
func visits_row() -> UiSettingRow:
	var row := UiSettingRow.new(UiSettingRow.Kind.TOGGLE, FARM_VISITS)
	row.name = "FarmVisits"
	row.on = _allow_visits
	_visits_toggle = row
	row.toggled.connect(func(on: bool): _send_visits(on))
	if _visits_sending: row.set_pending(true)
	elif not _visits_read: _read_visits()
	return row

func _read_visits() -> void:
	var api := _visits_api()
	if api == null: return
	_visits_read = true   # asked: a later Settings shows what came
	if is_instance_valid(_visits_toggle): _visits_toggle.set_pending(true)
	var got = await api.allows()
	if not is_inside_tree() or _visits_sending: return
	if got is bool: _allow_visits = got
	else: _visits_read = false   # not read: asked again the next time Settings opens
	if is_instance_valid(_visits_toggle):
		_visits_toggle.on = _allow_visits
		_visits_toggle.set_pending(false)

func _send_visits(on: bool) -> void:
	var api := _visits_api()
	_visits_sending = true
	if is_instance_valid(_visits_toggle): _visits_toggle.set_pending(true)
	var kept := false
	if api != null: kept = await api.set_allow(on)
	_visits_sending = false
	if kept: _allow_visits = on
	if not is_inside_tree(): return
	if is_instance_valid(_visits_toggle):
		_visits_toggle.on = _allow_visits
		_visits_toggle.set_pending(false)
	if not kept: toast().show_toast(RoomSafety.FAILED, ToastLayer.Severity.ERROR)

func _visits_api() -> RefCounted:
	if visits_api != null: return visits_api
	var net := get_node_or_null("/root/Net")
	if net == null or not net.account.signed_in() or net.client == null: return null
	visits_api = VisitsApi.new(net.client)
	return visits_api

## The page on top drawn again (`make`), if `page` is still on top.
func _redraw(page: Control, make: Callable) -> void:
	if pages.is_empty() or pages.back() != page or is_closing(): return
	_drop(pages.pop_back())
	make.call()

## The Blocked list asked again; `then(list_changed)` when what the pages show has changed. A failed read keeps the
## last list read; none read yet, the Blocked page shows its empty state (Settings' row keeps no number).
func _read_blocked(then: Callable) -> void:
	var api := _safety()
	if api == null: return
	var unblocks := _unblocks
	var got = await api.blocked_list()
	if unblocks != _unblocks or not is_inside_tree() or is_closing(): return
	var was := [_blocked, _blocked_read, _blocked_failed]
	if got is Array:
		_blocked = got
		_blocked_read = true
		_blocked_failed = false
	elif not _blocked_read: _blocked_failed = true
	if was != [_blocked, _blocked_read, _blocked_failed]: then.call(was[0] != _blocked or was[1] != _blocked_read)

## Unblock: the page has taken the row away already (no card, no toast); a failure puts it back with the network's line.
func _unblock(handle: String, page: Control) -> void:
	var api := _safety()
	_unblocks += 1
	var ok := false
	if api != null: ok = await api.unblock(handle)
	_unblocks += 1   # again at its answer: a read begun meanwhile may have been served before the Unblock was
	if ok:
		_blocked = _blocked.filter(func(r): return str(r.handle) != handle)
		return
	if not is_inside_tree(): return
	toast().show_toast(RoomSafety.FAILED, ToastLayer.Severity.ERROR)
	_redraw(page, open_blocked_players.bind(false))

func _safety() -> RefCounted:
	if safety != null: return safety
	var net := get_node_or_null("/root/Net")
	if net == null or not net.account.signed_in() or net.client == null: return null
	safety = SafetyApi.new(net.client)
	return safety

## The pages' toast (C-330's Unblock failure, C-392's `Farm visits` failure), under the page header. C-402 (SEN-C-327
## D-819 5B): the dark glass pill, centred SPACE_S5 under the header on one line, clear of the title and the back key.
func toast() -> ToastLayer:
	if not is_instance_valid(_toast):
		_toast = ToastLayer.new()
		add_child(_toast)
		_toast.anchor_pill(P0SettingsPage.header_bottom(_safe_top()) + UiTokens.SPACE_S5)
		if friends != null: friends.push_sink(_toast)
	move_child(_toast, -1)
	return _toast

func signed_in() -> bool:
	var net := get_node_or_null("/root/Net")
	return net != null and net.account.signed_in()

## Settings › Delete account (C-243): the account panel's delete step over the pages. Deleted (signed out when it
## closes), the pages close and `account_deleted` comes; kept, Settings stays as it was.
func open_delete_account() -> CanvasLayer:
	if is_instance_valid(_delete_panel) or not signed_in(): return null
	_delete_panel = load(ACCOUNT_PANEL).open(self, "delete", "", true, true) # the v3 look (C-85 ④), in English (C-144)
	_delete_panel.guest_login = false # the dynamic farm has no guest (C-146)
	var panel := _delete_panel
	panel.closed.connect(func(still_signed_in: bool):
		if _delete_panel == panel: _delete_panel = null
		if still_signed_in or is_closing(): return
		close()
		account_deleted.emit(), CONNECT_ONE_SHOT)
	return panel

## Settings › Sign out (C-293): the question over Settings; its Sign out signs this phone out.
func confirm_sign_out() -> Control:
	if is_instance_valid(_sign_out_card) or not signed_in(): return null
	var card: Control = SignOutCard.card("")
	(card.card.find_child("Title", true, false) as Label).text = SIGN_OUT_ASK
	(card.card.find_child("Body", true, false) as Label).hide()
	card.cancelled.connect(_cancel_sign_out)
	card.move_pressed.connect(_sign_out)
	_sign_out_card = card
	add_child(card)
	return card

## Cancel, the scrim or Back: the question goes and Settings stays; not once Sign out is on its way.
func _cancel_sign_out() -> void:
	if _signing_out or not is_instance_valid(_sign_out_card): return
	_sign_out_card.queue_free()
	_sign_out_card = null

## Revokes this phone's token and clears the saved account (no guest sign-in: C-146), its key in flight meanwhile;
## then the pages close and `signed_out` comes.
func _sign_out() -> void:
	var net := get_node_or_null("/root/Net")
	if _signing_out or net == null or not is_instance_valid(_sign_out_card): return
	_signing_out = true
	_sign_out_card.move.phase = CommandLifecycle.State.PENDING
	await net.sign_out(false)
	_signing_out = false
	if not is_inside_tree() or is_closing(): return
	close()
	signed_out.emit()

func open_licenses() -> P0SettingsPage:
	var page := P0SettingsPage.licenses(P0Legal.groups(), _safe_top(), _safe_bottom(), true)
	page.back_pressed.connect(back)
	page.open_pressed.connect(func(id: String):
		if str(P0Legal.row(id).get("page", "")) == "map_data": open_map_data()
		else: open_license_text(id))
	_push(page)
	return page

func open_license_text(id: String) -> P0SettingsPage:
	var r := P0Legal.row(id)
	var link: Dictionary = r.get("link", {}) if r.get("link") is Dictionary else {}
	var page := P0SettingsPage.text(str(r.get("title", "")), P0Legal.full_text(r), _safe_top(), _safe_bottom(), link, true)
	page.back_pressed.connect(back)
	page.open_pressed.connect(func(what: String): if what == "link" and str(link.get("url", "")) != "": ExternalLink.open(str(link.url)))
	_push(page)
	return page

## Map data: the credits and Improve this map in the browser; the switch is the map SDK's telemetry, on at once.
func open_map_data() -> P0SettingsPage:
	var page := P0SettingsPage.map_data(MapUsage.enabled(), _safe_top(), _safe_bottom(), true)
	page.back_pressed.connect(back)
	page.toggled.connect(func(what: String, on: bool): if what == "telemetry": MapUsage.set_enabled(on))
	page.open_pressed.connect(_open_map_data_row)
	_push(page)
	return page

func _open_map_data_row(what: String) -> void:
	match what:
		"mapbox_site": ExternalLink.open(MapUsage.MAPBOX_CREDIT)
		"osm_site": ExternalLink.open(MapUsage.OSM_CREDIT)
		"improve": ExternalLink.open(MapUsage.feedback_url(map_view))

## The existing dressing room over the map, as P0Ui.edit_look: these pages hide while it is on top, and the profile
## comes back when it closes — with `Look saved` after Done, as it was after Back.
func edit_look() -> Node:
	var router := get_node_or_null("/root/AppRouter")
	var avatar := get_node_or_null("/root/Avatar")
	var room: Node = router.push_instance(DRESS) if router != null and avatar != null else null
	if room == null: return null
	hide()
	var saved := [false]
	# The server's look taken in the room (SEN-C-552) was not saved by the player: no `Look saved` for it.
	var on_saved := func(_config): if not avatar.restoring: saved[0] = true
	avatar.outfit_saved.connect(on_saved)
	room.tree_exited.connect(func():
		avatar.outfit_saved.disconnect(on_saved)
		if not is_inside_tree() or is_queued_for_deletion(): return
		show()
		while pages.size() > 0:
			_drop(pages.pop_back())
		open_profile(saved[0]), CONNECT_ONE_SHOT)
	return room

## Settings › Version: this build's `0.4.4 (2026112501)`, as P0Legal words it. Android only ("" elsewhere: no row, no
## package). C-755: the gradle build's BuildConfig first, the installed package's record where that is not there; the
## row never goes (version_text).
static func version_line() -> String:
	if not Engine.has_singleton("AndroidRuntime"): return ""
	var build := _build_config_version()
	var package := _package_version()
	if package.has("failed"): print("C-755 Settings › Version: package record unread (%s); BuildConfig %s" % [package.failed, build])
	return version_text(build, package)

## The Version row from what was read ({name, code}, either may be missing): each part from BuildConfig, else from the
## package; `0.4.13 (2026112907)`, the code alone without a name (P0Legal's), the name alone without a code, `Unknown`
## with neither.
static func version_text(build: Dictionary, package: Dictionary) -> String:
	var name := str(build.get("name", ""))
	if name == "": name = str(package.get("name", ""))
	var code := int(build.get("code", 0))
	if code <= 0: code = int(package.get("code", 0))
	if code > 0: return P0Legal.version_line({"version": code, "name": name})
	return name if name != "" else "Unknown"

## BuildConfig's VERSION_NAME / VERSION_CODE: the gradle build (tools/android/overlay/build.gradle: buildConfig, namespace
## com.godot.game) writes the export preset's version there, public static constants Godot's JavaClass reads itself in
## C++ (no reflection from GDScript). {} without the class.
static func _build_config_version() -> Dictionary:
	var build = JavaClassWrapper.wrap("com.godot.game.BuildConfig")
	if build == null: return {}
	var name = build.get("VERSION_NAME")
	var code = build.get("VERSION_CODE")
	return {"name": name if name is String else "", "code": int(code) if code is int else 0}

## The installed package's record: {name, code}, with `failed` (the step and Java's exception) for what is not read.
## C-755: versionName is a field, which a JavaObject does not expose, and Field.get is hidden behind Godot's own
## Object.get (C-128), so it is read through a public getter handle — which gave nothing on Android 12 (0.4.13 on
## MRR-W39; Android 17 reads it). Most likely ART's: invokeWithArguments runs the handle through a spread invoker and
## asType, which ART before Android 13's method-handle rewrite does not take for a field getter; the logcat line
## (version_line) names the step and exception. The code is a plain method and reads everywhere.
static func _package_version() -> Dictionary:
	var context = Engine.get_singleton("AndroidRuntime").getApplicationContext()
	if context == null: return {"failed": "context"}
	var info = context.getPackageManager().getPackageInfo(context.getPackageName(), 0)
	if info == null: return {"failed": "package info " + _java_exception()}
	var code = info.getLongVersionCode()
	var out := {"code": int(code) if code is int else 0}
	var field = info.getClass().getField("versionName")
	var getter = JavaClassWrapper.wrap("java.lang.invoke.MethodHandles").publicLookup().unreflectGetter(field) if field != null else null
	if getter == null:
		out.failed = "getter " + _java_exception()
		return out
	var value = getter.invokeWithArguments(JavaClassWrapper.wrap("java.util.Collections").singletonList(info))
	var name := str(value.toString()) if value is Object else ""
	if name.is_empty() or name.begins_with("<"): out.failed = "invokeWithArguments " + _java_exception()
	else: out.name = name
	return out

## The last Java call's exception, `-` without one.
static func _java_exception() -> String:
	var e = JavaClassWrapper.get_exception()
	return str(e.toString()) if e != null else "-"

## System insets (status bar, gesture bar) in UI units; 0 on desktop, as P0Ui's.
func _safe_top() -> float:
	if not is_inside_tree() or not (OS.has_feature("android") or OS.has_feature("ios")): return 0.0
	return UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(),
		get_viewport().get_visible_rect().size, 0.0).y

func _safe_bottom() -> float:
	if not is_inside_tree() or not (OS.has_feature("android") or OS.has_feature("ios")): return 0.0
	return UIMetrics.safe_margins(DisplayServer.get_display_safe_area(), DisplayServer.window_get_size(),
		get_viewport().get_visible_rect().size, 0.0).w
