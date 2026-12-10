extends SceneTree
## C-531: the dynamic farm's first-launch age page (age_gate.gd, the map's age_first()). It shows when this phone kept no
## answer (a new install and an older one updated alike), 14 by the year passes, only yes / no is kept (never the year),
## a no closes chat and voice, an answered phone is not asked again, Back closes Born in …? first. Off by default
## (SEN-Q-835 D4: the second batch turns it on): off, nobody is asked and chat / voice are not restricted.
## C-718 (SEN-Q-871 point 6): signed in, the map takes the server's answer for the account before the page, so another
## phone of the same account is not asked again; none there (a new account, voice off) or no network: the page as before.
const AgeGate := preload("res://modules/dynamic_farm/age_gate.gd")
const VoiceTeamApi := preload("res://modules/dynamic_farm/parcel_voice_team_api.gd")
const Android := preload("res://scenes/map_poc/map_bridge_android.gd")
class JavaWrapper extends Node:
	var calls := 0
	func has_java_method(method: String) -> bool: return method == "moveTaskToBack"
	func moveTaskToBack() -> void: calls += 1
## The map with only what age_first() and Back use (its HUD); the rest of the page stays out.
class MapPage extends "res://scenes/dynamic_farm/dynamic_farm_map.gd":
	var quits := 0
	func _ready() -> void:
		_hud = Control.new(); add_child(_hud)
	func _quit_preview() -> void: quits += 1

var checked := 0
var failed := 0
var record := ""

func _initialize() -> void: _run.call_deferred()

func verify(value: bool, label: String) -> void:
	checked += 1
	if not value: failed += 1
	print("PASS " if value else "FAIL ", label)

func _fresh() -> void:
	if FileAccess.file_exists(record): DirAccess.remove_absolute(record)

func _raw() -> String:
	return FileAccess.get_file_as_string(record) if FileAccess.file_exists(record) else ""

## The page up over a map, a year picked, Continue, then Yes on Born in …?.
func _answer(page: MapPage, year: int) -> void:
	var age = page._age_page
	age.wheel.pick(year)
	age.go.activated.emit()
	age.confirm.move.activated.emit()
	await process_frame

## The page up over `page` (untyped: its script is loaded at run time, age_gate.gd).
func _age(page: MapPage):
	return page._age_page

## C-718: a server for the age answer: `team` is GET /parcels/voice/team's reply ({ok, status, json}); every request is
## logged in `sent` as [method, path, body].
func _server(team: Dictionary, sent: Array) -> RefCounted:
	var api := VoiceTeamApi.new()
	api.request = func(method: String, path: String, body: Variant) -> Dictionary:
		sent.append([method, path, body])
		await process_frame
		if path == "/parcels/voice/team": return team
		if path == "/parcels/voice/age":
			return {"ok": true, "status": 200, "json": {"ok": true, "age_ok": body.ok}}
		return {"ok": false, "status": 404, "json": {}}
	return api

func _team_reply(age_ok: Variant) -> Dictionary:
	return {"ok": true, "status": 200, "json": {"ok": true, "available": true, "max": 8, "team": null, "invites": [],
		"age_ok": age_ok, "age_gate": true, "voice_banned_until": null}}

## A map signed in to an account whose server answers `team`; age_first() started. [page, done, sent].
func _signed_in_map(team: Dictionary) -> Array:
	var page := MapPage.new()
	var sent := []
	page.age_api = _server(team, sent)
	root.add_child(page)
	await process_frame
	var done := []
	(func(): done.append(await page.age_first())).call()
	for i in 4: await process_frame
	return [page, done, sent]

func _posts(sent: Array) -> Array:
	return sent.filter(func(r): return r[0] == "POST" and r[1] == "/parcels/voice/age")

func _c718() -> void:
	ProjectSettings.set_setting(AgeGate.SETTING, true)
	# Signed in first, then the age page (the map's _ready): the account's answer can be read before asking.
	var src := FileAccess.get_file_as_string("res://scenes/dynamic_farm/dynamic_farm_map.gd")
	var sign_at := src.find("if not await signed_in_first(): return")
	var age_at := src.find("if not await age_first(): return")
	verify(sign_at > 0 and age_at > sign_at, "the map signs in before the age page (C-718)")
	# Phone B, same account, answered yes on phone A: not asked, the server's yes kept here; chat and voice open.
	_fresh()
	var r := await _signed_in_map(_team_reply(true))
	var page: MapPage = r[0]
	verify(r[1] == [true] and page._age_page == null and page.get_node_or_null("AgeLayer") == null and page._hud.visible,
		"another phone, the server has a yes: no age page")
	verify(r[2].size() == 1 and r[2][0][0] == "GET" and r[2][0][1] == "/parcels/voice/team", "the server's answer read once")
	verify(JSON.parse_string(_raw()) == {"age_ok": true} and AgeGate.chat_allowed() and AgeGate.voice_allowed(),
		"the server's yes kept on this phone: chat and voice open")
	verify(_posts(r[2]).is_empty(), "nothing sent back")
	page.queue_free(); await process_frame
	# Answered no on phone A: not asked either, the no holds here (chat and voice closed).
	_fresh()
	r = await _signed_in_map(_team_reply(false))
	page = r[0]
	verify(r[1] == [true] and page._age_page == null, "another phone, the server has a no: no age page")
	verify(JSON.parse_string(_raw()) == {"age_ok": false} and not AgeGate.chat_allowed() and not AgeGate.voice_allowed(),
		"the server's no kept on this phone: no chat, no voice")
	page.queue_free(); await process_frame
	# A new account (the server has none): the page as before; its answer kept and sent to the server.
	_fresh()
	r = await _signed_in_map(_team_reply(null))
	page = r[0]
	verify(r[1].is_empty() and page._age_page != null and not page._hud.visible, "a new account (no answer on the server): the age page")
	await _answer(page, 2001)
	for i in 3: await process_frame
	verify(r[1] == [true] and JSON.parse_string(_raw()) == {"age_ok": true}, "answered: kept on this phone")
	verify(_posts(r[2]).size() == 1 and _posts(r[2])[0][2] == {"ok": true}, "and sent to the server (only yes / no)")
	page.queue_free(); await process_frame
	_fresh()
	r = await _signed_in_map(_team_reply(null))
	page = r[0]
	await _answer(page, 2013)
	for i in 3: await process_frame
	verify(JSON.parse_string(_raw()) == {"age_ok": false} and _posts(r[2]).size() == 1 and _posts(r[2])[0][2] == {"ok": false},
		"a new account under 14: no kept and sent")
	page.queue_free(); await process_frame
	# No network (nothing came back): not skipped, the page; no crash.
	_fresh()
	r = await _signed_in_map({"ok": false, "status": 0, "json": {}})
	page = r[0]
	verify(r[1].is_empty() and page._age_page != null and AgeGate.needs_asking() and not AgeGate.chat_allowed(),
		"no network: the age page, not skipped (no chat, no voice until answered)")
	await _answer(page, 2003)
	for i in 3: await process_frame
	verify(r[1] == [true] and JSON.parse_string(_raw()) == {"age_ok": true}, "answered with no network: kept, the map goes on")
	page.queue_free(); await process_frame
	# A server error and the server's voice off (no answer kept there): the page.
	for reply in [{"ok": false, "status": 500, "json": {"ok": false}}, {"ok": false, "status": 503, "json": {"ok": false, "code": "VOICE_UNAVAILABLE"}}]:
		_fresh()
		r = await _signed_in_map(reply)
		page = r[0]
		verify(r[1].is_empty() and page._age_page != null, "server %d: the age page" % reply.status)
		page.queue_free(); await process_frame
	# Answered on this phone: the server is not asked.
	AgeGate.keep(true)
	r = await _signed_in_map(_team_reply(false))
	page = r[0]
	verify(r[1] == [true] and r[2].is_empty() and page._age_page == null, "answered on this phone: no page, the server not read here")
	page.queue_free(); await process_frame
	# adopt(): the server's answer kept when this phone has none or it is a no; a server yes never undoes this phone's no.
	_fresh()
	verify(not AgeGate.adopt(null) and not AgeGate.answered(), "adopt: no answer on the server changes nothing")
	verify(AgeGate.adopt(true) and AgeGate.passed(), "adopt: none here, the server's yes")
	verify(AgeGate.adopt(false) and AgeGate.answered() and not AgeGate.passed(), "adopt: a yes here, the server's no wins")
	verify(not AgeGate.adopt(true) and not AgeGate.passed(), "adopt: a no here stays a no")
	_fresh()

func _run() -> void:
	record = OS.get_user_data_dir().path_join("c531_age_gate_test_%d.json" % OS.get_process_id())
	AgeGate.record_path = record
	_fresh()
	verify(AgeGate.RECORD == "user://dynamic_farm_age.json", "kept in its own file on this phone")
	# On by default since the room channel (C-530, SEN-Q-835 D4: the second batch switches it on with the channel).
	verify(AgeGate.DEFAULT_ON and AgeGate.enabled(), "on by default (sensen/dynamic_farm/age_gate, C-530)")
	# Off (a package that sets it false): nobody is asked, chat and voice are not held back, the map goes straight on.
	ProjectSettings.set_setting(AgeGate.SETTING, false)
	verify(not AgeGate.needs_asking() and not AgeGate.answered(), "off: a new install is not asked")
	verify(AgeGate.chat_allowed() and AgeGate.voice_allowed(), "off: chat and voice open")
	var off_page := MapPage.new(); root.add_child(off_page); await process_frame
	var off_done := []
	(func(): off_done.append(await off_page.age_first())).call()
	await process_frame
	verify(off_done == [true] and off_page._age_page == null and off_page.get_node_or_null("AgeLayer") == null and off_page._hud.visible,
		"off: the map opens with no age page")
	verify(_raw() == "", "off: nothing kept")
	off_page.queue_free(); await process_frame
	# On (the second batch's cards switch it on): everything below.
	ProjectSettings.set_setting(AgeGate.SETTING, true)
	verify(AgeGate.enabled(), "switched on")
	verify(AgeGate.needs_asking() and not AgeGate.answered(), "on, nothing kept: asked (a new install)")
	verify(not AgeGate.chat_allowed() and not AgeGate.voice_allowed(), "not answered: no chat, no voice")
	# An older install updated: its own files are there, this one is not. It is asked the same way.
	var old_save := OS.get_user_data_dir().path_join("c531_old_install_%d.json" % OS.get_process_id())
	var f := FileAccess.open(old_save, FileAccess.WRITE); f.store_string("{\"account\":\"kept\"}"); f = null
	verify(AgeGate.needs_asking(), "an older install's own save does not answer it: asked after the update")
	DirAccess.remove_absolute(old_save)
	# 14 by the year (P0's rule).
	for c in [[2012, 2026, true], [2013, 2026, false], [1990, 2026, true], [2026, 2026, false]]:
		verify(AgeGate.ok_for(int(c[0]), int(c[1])) == bool(c[2]), "%d in %d: %s" % [c[0], c[1], "passes" if c[2] else "does not pass"])

	# The page: P0's AGE without the consent row.
	var p = AgeGate.page(2026)
	p.animate = false
	root.add_child(p); p.size = Vector2(360, 800); await process_frame
	verify(p.consent == null and p.find_child("Consent", true, false) == null and p.find_child("Rule", true, false) == null,
		"no consent row and no zero-tolerance line")
	var title := p.find_child("Title", true, false) as Label
	verify(title != null and title.text == "What year were you born?", "asks the birth year")
	verify(p.go.label == "Pick your birth year" and p.go.disabled, "the key says pick a year first")
	p.wheel.pick(2001)
	verify(p.go.label == "Continue" and not p.go.disabled, "a year picked: Continue")
	p.queue_free(); await process_frame

	# The map (not signed in here): first launch asks; yes is kept as yes alone.
	var page := MapPage.new(); root.add_child(page); await process_frame
	var done := []
	var go := func(): done.append(await page.age_first())
	go.call()
	await process_frame
	var layer := page.get_node_or_null("AgeLayer") as CanvasLayer
	verify(layer != null and layer.layer > 70 and page._age_page != null and _age(page).is_inside_tree(),
		"the age page stands over the map (over the sign-in panel's layer)")
	verify(not page._hud.visible and done.is_empty(), "the map's keys are hidden until it is answered")
	_age(page).wheel.pick(2003)
	_age(page).go.activated.emit()
	var confirm = _age(page).confirm
	verify(confirm != null and (confirm.find_child("Title", true, false) as Label).text == "Born in 2003?", "Continue asks Born in 2003?")
	# Back closes Born in …? first, the page as it was; nothing kept yet.
	verify(page.is_back_navigation_locked() and _age(page).confirm == null and _age(page).wheel.year == 2003 and page.quits == 0,
		"Back closes Born in …?, the year still picked")
	verify(_raw() == "" and done.is_empty(), "nothing kept before Yes")
	_age(page).go.activated.emit()
	_age(page).confirm.move.activated.emit()
	await process_frame
	verify(done == [true], "Yes: the map goes on")
	verify(page._age_page == null and page._hud.visible, "the page goes, the map's keys come back")
	await process_frame
	verify(page.get_node_or_null("AgeLayer") == null, "its layer is gone")
	verify(JSON.parse_string(_raw()) == {"age_ok": true}, "only yes is kept: %s" % _raw())
	verify(not _raw().contains("2003"), "the year is never kept")
	verify(AgeGate.chat_allowed() and AgeGate.voice_allowed(), "old enough: chat and voice open")
	# Answered: not asked again.
	done.clear()
	go.call()
	await process_frame
	verify(done == [true] and page._age_page == null and page.get_node_or_null("AgeLayer") == null, "answered: not asked again")
	page.queue_free(); await process_frame

	# Under 14 by the year: the game goes on, chat and voice stay closed; only no is kept.
	_fresh()
	page = MapPage.new(); root.add_child(page); await process_frame
	done.clear()
	go = func(): done.append(await page.age_first())
	go.call()
	await process_frame
	await _answer(page, 2013)
	verify(done == [true], "a no still opens the map")
	verify(JSON.parse_string(_raw()) == {"age_ok": false} and not _raw().contains("2013"), "only no is kept: %s" % _raw())
	verify(AgeGate.answered() and not AgeGate.needs_asking(), "a no is not asked again")
	verify(not AgeGate.chat_allowed() and not AgeGate.voice_allowed(), "under 14: no chat, no voice")
	page.queue_free(); await process_frame

	# Back on the page itself leaves the app (the task to the background) as on the sign-in panel.
	_fresh()
	var wrapper := JavaWrapper.new(); root.add_child(wrapper)
	var bridge := Android.new(); bridge._plugin = wrapper
	page = MapPage.new(); root.add_child(page); page._bridge = bridge; await process_frame
	done.clear()
	go = func(): done.append(await page.age_first())
	go.call()
	await process_frame
	verify(page.is_back_navigation_locked() and wrapper.calls == 1 and page.quits == 0 and page._age_page != null,
		"Back on the page: the app goes to the background, the page stays")
	page._bridge = null
	page.is_back_navigation_locked()
	verify(page.quits == 1, "no bridge: Back quits")
	verify(_raw() == "", "nothing kept by Back")
	# Switched off again: not asked.
	page.queue_free(); await process_frame
	ProjectSettings.set_setting(AgeGate.SETTING, false)
	verify(not AgeGate.needs_asking(), "switched off: not asked")
	ProjectSettings.set_setting(AgeGate.SETTING, null)
	verify(AgeGate.enabled(), "the setting cleared: on again (the default since C-530)")
	# A record that cannot be read is no answer: asked again once on.
	ProjectSettings.set_setting(AgeGate.SETTING, true)
	f = FileAccess.open(record, FileAccess.WRITE); f.store_string("{\"age_ok\": \"yes\"}"); f = null
	verify(AgeGate.needs_asking() and not AgeGate.chat_allowed(), "an unreadable answer is no answer")
	# On, a phone that kept a no is held back.
	AgeGate.keep(false)
	verify(not AgeGate.needs_asking() and not AgeGate.chat_allowed() and not AgeGate.voice_allowed(), "on, a kept no: no chat, no voice")
	ProjectSettings.set_setting(AgeGate.SETTING, null)
	wrapper.queue_free()
	await _c718()
	ProjectSettings.set_setting(AgeGate.SETTING, null)
	_fresh()
	await process_frame
	print("AGE_GATE checks=%d failures=%d" % [checked, failed])
	quit(1 if failed else 0)
