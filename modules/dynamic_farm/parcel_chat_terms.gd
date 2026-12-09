extends RefCounted
## Agree to the Terms of Service before the first chat (C-526; SEN-C-514 §4.4, SEN-C-513's first batch). One per signed-in
## session: the Friends panel, a message thread and the room's chat field (C-524, C-525, C-530) open only after
## `await ensure(layer)` is true. It asks the server first (the agreement is the account's, so another phone asks
## nothing); not agreed to the current version, it shows ChatTermsCard over `layer` and posts the agreement on Continue.
##   ensure(layer) → true: agreed (now or before; remembered for this session) — open the chat place
##                   false: Not now, or the server could not be read — stay where the player was
##   refused()     → a send the server refused with TERMS_REQUIRED (the version moved on): the next ensure asks again.
## The server refuses every message without the current version agreed (ChatTerms.check), so this is the player's way
## through, not the guard. A failed read or post shows `Didn't go through · try again` on `toast` (when given); a failed
## post keeps the card, its tick and all, for another Continue.

const Api := preload("res://modules/dynamic_farm/parcel_chat_terms_api.gd")
const Card := preload("res://scenes/dynamic_farm/chat_terms_card.gd")
const FAILED := "Didn't go through · try again"

var api: RefCounted
## The farm's toast layer; null shows nothing.
var toast: ToastLayer
## Agreed this session to the version the server named (0: not known to be agreed).
var agreed_version := 0
## The card while it is up (tests, and a second ensure while it is up answers with the first).
var card: Control
## Where the link goes (tests read it instead of a browser): the server's page for the version on the card.
var page := ""
var _waiting := false

## C-530: one gate a sign-in, shared by every chat place (C-526's plan: the Friends panel, a thread, the room's chat):
## the gate for this token, made the first time it is asked for; another token (a new sign-in, another account) gets a
## new one and the old is dropped.
static var _shared: RefCounted
static var _shared_token := ""

static func for_client(client: ApiClient) -> RefCounted:
	if client == null: return null
	if _shared == null or _shared_token != client.token:
		_shared = (load("res://modules/dynamic_farm/parcel_chat_terms.gd") as GDScript).new(Api.new(client))
		_shared_token = client.token
	return _shared

func _init(p_api: RefCounted = null, p_toast: ToastLayer = null) -> void:
	api = p_api if p_api != null else Api.new()
	toast = p_toast

func ensure(layer: Control) -> bool:
	if agreed_version > 0: return true
	if _waiting:   # already asking (a second tap on the entry): the first answer is this one's too
		var tree := Engine.get_main_loop() as SceneTree   # the layer may have left the tree meanwhile
		while _waiting: await tree.process_frame
		return agreed_version > 0
	_waiting = true
	var ok := await _ask(layer)
	_waiting = false
	return ok

func refused() -> void:
	agreed_version = 0

func _ask(layer: Control) -> bool:
	var s = await api.status()
	if s == null:
		_failed()
		return false
	if s.agreed:
		agreed_version = int(s.version)
		return true
	if not is_instance_valid(layer) or not layer.is_inside_tree(): return false
	var version := int(s.version)
	page = str(s.url)
	card = Card.new(bool(s.updated), page != "")
	card.link_pressed.connect(func(): if page != "": ExternalLink.open(page))
	layer.add_child(card)
	while true:
		var yes: bool = await card.answered
		if not yes: break
		card.busy = true
		var r: Dictionary = await api.agree(version)
		if not is_instance_valid(card): return false
		card.busy = false
		if not card.is_inside_tree() and str(r.result) != "agreed": break   # taken away meanwhile: nobody can answer it again
		match str(r.result):
			"agreed":
				agreed_version = version
				break
			"outdated":   # the terms changed under the card: the new version's (and its page), ticked again
				version = int(r.version)
				var now = await api.status()
				if not is_instance_valid(card): return false
				if now != null:
					version = int(now.version)
					page = str(now.url)
				card.show_updated()
			_:
				_failed()
	var ok := agreed_version > 0
	if is_instance_valid(card): card.queue_free()
	card = null
	return ok

func _failed() -> void:
	if toast != null: toast.show_toast(FAILED, ToastLayer.Severity.ERROR)
