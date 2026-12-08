extends SceneTree
## C-526: agree to the Terms of Service before the first chat (SEN-C-514 §4.4), headless on a scripted server
## (ParcelChatTermsApi.request):
## - not agreed: ensure shows the card (`Before you chat`, the rule line, the unticked consent row, `Agree to continue`
##   grey till ticked, then `Continue`); Continue posts the version shown and ensure is true; nothing is posted before;
## - agreed (on this phone or another: the server says so): no card, ensure true at once, and later ensures ask nothing;
## - Not now and the scrim: false, nothing posted; asked again on the next ensure;
## - the version moved on (agreed to an older one): titled `We've updated our terms`; a post the server answers with
##   TERMS_OUTDATED keeps the card, retitled and unticked, and the next Continue posts the new version;
## - a failed post keeps the card and its tick with `Didn't go through · try again`; an unread status shows the same and
##   opens nothing; refused() (a send refused with TERMS_REQUIRED) makes the next ensure ask the server again;
## - under the game's Chinese every word on the card stays English (V-1856: the key had shown `继续`);
## - the link: shown only with an https page, opening that page; the card taken away while up answers Not now;
## - ParcelChatTermsApi's requests and its reading of the answers.
## Loaded at run time: they use autoloads (Localization), which a preload here would compile before.
var Terms: GDScript
var Api: GDScript
var Card: GDScript

var checks := 0
var failures := 0

func _initialize() -> void:
	create_timer(120.0).timeout.connect(func():
		print("FAIL timed out")
		print("CHAT_TERMS checks=%d failures=%d" % [checks, failures + 1])
		quit(1))
	_run.call_deferred()

func verify(value: bool, label: String) -> void:
	checks += 1
	if not value: failures += 1
	print("PASS " if value else "FAIL ", label)

func frames(n := 2) -> void:
	for i in n: await process_frame

## The scripted server: every request noted; status / agree answer from these.
var sent: Array = []
var status_answer := {}
var agree_answers: Array = []   # one per POST, in order; empty → ok
var answer := {}                # ParcelChatTermsApi's own checks: every request's answer
func api() -> RefCounted:
	var a: RefCounted = Api.new()
	a.request = func(method: String, path: String, body) -> Dictionary:
		sent.append([method, path, body])
		await process_frame
		if method == "GET": return status_answer
		return agree_answers.pop_front() if not agree_answers.is_empty() else {"ok": true, "json": {"ok": true, "version": body.version, "agreed_at": 1}}
	return a

func status(version: int, agreed: bool, was = null, url := "https://gensen.app/terms-test") -> Dictionary:
	return {"ok": true, "json": {"ok": true, "version": version, "url": url, "agreed": agreed, "agreed_version": was, "agreed_at": null}}

func posts() -> Array: return sent.filter(func(s): return s[0] == "POST")

## ensure() run aside; its answer lands in `result` ([] until then).
func start(gate: RefCounted, layer: Control) -> Array:
	var result: Array = []
	var go := func(): result.append(await gate.ensure(layer))
	go.call()
	return result

func _run() -> void:
	Terms = load("res://modules/dynamic_farm/parcel_chat_terms.gd")
	Api = load("res://modules/dynamic_farm/parcel_chat_terms_api.gd")
	Card = load("res://scenes/dynamic_farm/chat_terms_card.gd")
	var layer := Control.new()
	layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(layer)
	var toast := ToastLayer.new()
	root.add_child(toast)

	# ---- not agreed: the card, the tick, Continue posts the version shown
	status_answer = status(1, false)
	var gate: RefCounted = Terms.new(api(), toast)
	var r := start(gate, layer)
	await frames(4)
	var card: Control = gate.card
	verify(card != null and card.get_parent() == layer, "not agreed: the card over the layer")
	verify(sent == [["GET", "/parcels/chat/terms", null]], "it asked the server first, posted nothing")
	verify(card.title.text == "Before you chat", "titled Before you chat")
	verify((card.find_child("Rule", true, false) as Label).text.begins_with("Be kind."), "the one rule line")
	verify(not card.consent.checked, "never ticked for the player")
	verify(card.go.label == "Agree to continue" and card.go.disabled, "the key grey: Agree to continue")
	card.go.pressed.emit()
	await frames(2)
	verify(posts().is_empty() and r.is_empty(), "the grey key posts nothing")
	card.consent.checked = true
	card.consent.toggled.emit(true)
	verify(card.go.label == "Continue" and not card.go.disabled, "ticked: Continue")
	card.go.pressed.emit()   # answered at once; the post waits a frame
	verify(card.busy and card.go.phase == CommandLifecycle.State.PENDING, "posting: the key pending")
	card.cancel.pressed.emit()   # Not now while posting: nothing
	await frames(4)
	verify(posts() == [["POST", "/parcels/chat/terms", {"version": 1}]], "Continue posted version 1, once")
	verify(r == [true], "agreed: ensure is true")
	await frames(1)
	verify(gate.card == null and not is_instance_valid(card) or card.is_queued_for_deletion(), "the card goes")
	sent.clear()
	verify(await gate.ensure(layer) == true and sent.is_empty(), "agreed this session: the next ensure asks nothing")
	gate.refused()
	status_answer = status(1, true, 1)
	verify(await gate.ensure(layer) == true and sent.size() == 1 and sent[0][0] == "GET", "after refused(): the server is asked again")

	# ---- agreed on another phone: no card
	sent.clear()
	status_answer = status(1, true, 1)
	gate = Terms.new(api(), toast)
	verify(await gate.ensure(layer) == true, "agreed before (any phone): true")
	verify(gate.card == null and layer.get_child_count() == 0 and posts().is_empty(), "no card, nothing posted")

	# ---- Not now and the scrim
	for how in ["Not now", "the scrim"]:
		sent.clear()
		status_answer = status(1, false)
		gate = Terms.new(api(), toast)
		r = start(gate, layer)
		await frames(4)
		card = gate.card
		card.consent.checked = true
		if how == "Not now": card.cancel.pressed.emit()
		else:
			var tap := InputEventMouseButton.new()
			tap.button_index = MOUSE_BUTTON_LEFT
			tap.pressed = true
			(card.find_child("Scrim", true, false) as Control).gui_input.emit(tap)
		await frames(2)
		verify(r == [false] and posts().is_empty(), how + ": false, nothing posted")
		await frames(1)
		verify(layer.get_child_count() == 0, how + ": the card goes")
		sent.clear()
		r = start(gate, layer)
		await frames(4)
		verify(gate.card != null and sent.size() == 1, how + ": the next ensure asks again")
		gate.card.cancel.pressed.emit()
		await frames(3)

	# ---- the version moved on
	sent.clear()
	status_answer = status(2, false, 1)
	gate = Terms.new(api(), toast)
	r = start(gate, layer)
	await frames(4)
	card = gate.card
	verify(card.title.text == "We've updated our terms", "agreed to an older version: We've updated our terms")
	status_answer = status(3, false, 1, "https://gensen.app/terms-v3")
	agree_answers = [{"ok": false, "json": {"ok": false, "code": "TERMS_OUTDATED", "version": 3}}]
	card.consent.checked = true
	card.go.pressed.emit()
	await frames(8)
	verify(r.is_empty() and gate.card == card, "TERMS_OUTDATED: still asking, the same card")
	verify(card.title.text == "We've updated our terms" and not card.consent.checked and card.go.disabled, "retitled, unticked, grey")
	verify(gate.page == "https://gensen.app/terms-v3", "the new version's page")
	card.consent.checked = true
	card.consent.toggled.emit(true)
	card.go.pressed.emit()
	await frames(4)
	verify(posts() == [["POST", "/parcels/chat/terms", {"version": 2}], ["POST", "/parcels/chat/terms", {"version": 3}]], "then version 3 posted")
	verify(r == [true], "agreed to the new version: true")

	# ---- a failed post keeps the card; an unread status opens nothing
	sent.clear()
	status_answer = status(1, false)
	agree_answers = [{"ok": false, "json": {}}]
	gate = Terms.new(api(), toast)
	r = start(gate, layer)
	await frames(4)
	card = gate.card
	card.consent.checked = true
	card.consent.toggled.emit(true)
	card.go.pressed.emit()
	await frames(4)
	verify(r.is_empty() and gate.card == card and card.consent.checked and not card.busy, "failed: the card stays, ticked")
	verify(_toast_text(toast) == "Didn't go through · try again", "failed: Didn't go through · try again")
	card.go.pressed.emit()
	await frames(4)
	verify(r == [true] and posts().size() == 2, "Continue again: agreed")
	await frames(2)
	sent.clear()
	status_answer = {"ok": false, "json": {}}
	gate = Terms.new(api(), toast)
	verify(await gate.ensure(layer) == false and layer.get_child_count() == 0, "unread status: false, no card")

	# ---- the link; taken away while up
	sent.clear()
	ExternalLink.asked.clear()
	status_answer = status(1, false)
	gate = Terms.new(api(), toast)
	r = start(gate, layer)
	await frames(4)
	card = gate.card
	verify(card.consent.links == ["Terms of Service"], "with a page: Terms of Service is a link")
	card.consent.link_pressed.emit(0)
	verify(ExternalLink.asked == ["https://gensen.app/terms-test"], "the link opens the server's page")
	verify(not card.consent.checked, "the link leaves the box as it was")
	card.get_parent().remove_child(card)
	await frames(2)
	verify(r == [false], "taken away while up: Not now")
	await frames(1)
	verify(not is_instance_valid(card), "and the gate lets it go")
	sent.clear()
	status_answer = status(1, false, null, "http://example.com/terms")
	gate = Terms.new(api(), toast)
	r = start(gate, layer)
	await frames(4)
	verify(gate.card.consent.links.is_empty() and gate.page == "", "no https page: no link")
	gate.card.cancel.pressed.emit()
	await frames(3)

	# ---- taken away while posting, and the post fails: ensure answers false, and the next ensure asks again (V-1849 ①)
	sent.clear()
	status_answer = status(1, false)
	agree_answers = [{"ok": false, "json": {}}]
	gate = Terms.new(api(), toast)
	r = start(gate, layer)
	await frames(4)
	card = gate.card
	card.consent.checked = true
	card.consent.toggled.emit(true)
	card.go.pressed.emit()
	layer.remove_child(card)   # the layer's page closed while the post was on its way
	await frames(4)
	verify(r == [false], "taken away while posting and the post failed: false, not stuck")
	r = start(gate, layer)
	await frames(4)
	verify(gate.card != null and gate.card.get_parent() == layer, "the next ensure asks again (not stuck behind the first)")
	gate.card.cancel.pressed.emit()
	await frames(3)

	# ---- English under the game's Chinese (C-526 V-1856: the zh_CN table has `Continue`, the key showed `继续`)
	var zh := Translation.new()
	zh.locale = "zh_CN"
	for src in ["Before you chat", "We've updated our terms", "Continue", "Agree to continue", "Not now", "Terms of Service",
			"I agree to the Terms of Service", Card.RULE]:
		zh.add_message(src, "中文" + str(src.length()))
	TranslationServer.add_translation(zh)
	var was_locale := TranslationServer.get_locale()
	TranslationServer.set_locale("zh_CN")
	await frames(1)
	var outside := Button.new()
	outside.text = "Continue"
	root.add_child(outside)
	verify(String(outside.atr(outside.text)) != "Continue", "zh_CN: an ordinary key elsewhere is translated (the check is live)")
	for updated in [false, true]:
		card = Card.new(updated, true)
		layer.add_child(card)
		card.consent.checked = true
		card.consent.toggled.emit(true)
		await frames(1)
		var shown := {}
		for n in card.find_children("*", "", true, false):
			if (n is Label or n is Button) and str(n.text) != "": shown[str(n.atr(n.text))] = str(n.text)
		verify(shown.keys().all(func(k): return k == shown[k]), "zh_CN: every label and key draws its English text: " + JSON.stringify(shown))
		verify(card.go.text == "Continue" and shown.has("Continue"), "zh_CN: the ticked key reads Continue")
		verify(shown.has("Before you chat" if not updated else "We've updated our terms") and shown.has("Not now"), "zh_CN: title and Not now in English")
		verify(card.consent.line.get_parsed_text() == "I agree to the Terms of Service", "zh_CN: the consent row in English, its link found")
		verify(shown.has(Card.RULE), "zh_CN: the rule line in English")
		card.queue_free()
		await frames(1)
	outside.queue_free()
	TranslationServer.set_locale(was_locale)
	TranslationServer.remove_translation(zh)

	# ---- the API's reading of answers
	var a: RefCounted = Api.new()
	a.request = func(_m, _p, _b) -> Dictionary: return answer   # the member: a lambda keeps a local's value at its making
	answer = {"ok": true, "json": {"ok": true, "version": 2.0, "url": "https://gensen.app/t", "agreed": false, "agreed_version": 1.0}}
	verify(await a.status() == {"version": 2, "url": "https://gensen.app/t", "agreed": false, "updated": true}, "status: floats read as ints, updated")
	answer = {"ok": true, "json": {"ok": true, "version": 1, "url": "", "agreed": false, "agreed_version": null}}
	verify((await a.status()).updated == false, "never agreed: not updated")
	for bad in [{"ok": true, "json": {"version": 0, "agreed": false}}, {"ok": true, "json": {"version": 1.5, "agreed": false}},
			{"ok": true, "json": {"version": 1}}, {"ok": false, "json": {"version": 1, "agreed": true}}]:
		answer = bad
		verify(await a.status() == null, "unreadable status → null: " + JSON.stringify(bad))
	answer = {"ok": false, "json": {"ok": false, "code": "TERMS_OUTDATED", "version": 4}}
	verify(await a.agree(3) == {"result": "outdated", "version": 4}, "409 → outdated with the new version")
	answer = {"ok": false, "json": {"ok": false, "code": "UNAUTHENTICATED"}}
	verify((await a.agree(3)).result == "failed", "401 → failed")
	answer = {"ok": true, "json": {"ok": true, "version": 3}}
	verify((await a.agree(3)).result == "agreed", "200 → agreed")
	verify(Api.new().request.is_valid() == false and (await Api.new().status()) == null, "no client: null")

	print("CHAT_TERMS checks=%d failures=%d" % [checks, failures])
	quit(0 if failures == 0 else 1)

func _toast_text(t: ToastLayer) -> String:
	for l in t.find_children("*", "Label", true, false):
		if (l as Label).visible and (l as Label).text != "": return (l as Label).text
	return ""
