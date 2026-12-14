extends RefCounted
## SEN-C-824: the voice team's faces show each player's own avatar picture (the head-and-shoulders photo of their saved
## look, AvatarPhoto, SEN-C-322), not the stand-in head. The server gives every team member (and every member of a team
## that invited this player) the picture's sha256, null without one (ParcelVoiceTeamApi.read_team: `avatar`, "" for
## none); the picture itself is asked for by handle (ParcelVoiceTeamApi.picture, GET /v1/parcels/voice/team/avatar/:handle),
## only by teammates and invitees. Owned by ParcelVoiceTeam (pictures); the faces ask texture(handle, sha) and redraw on
## `arrived`.
## - This player's own face is this phone's photo (own), shown at once, even before the server has its copy.
## - A picture is asked for once per (handle, sha256); a newer sha256 asks again, the older picture showing meanwhile. A
##   refusal (NO_AVATAR, NOT_FOUND, no network) waits RETRY_MS before the same one is asked again. Without a sha256 (the
##   server says the player has none) the face is the stand-in.
## - Kept in memory only, at most KEEP players (the oldest goes first); clear() (another account) drops them all, and an
##   answer to a question asked before is dropped too.

signal arrived(handle: String)

const RETRY_MS := 30000
const KEEP := 24

## func(handle: String) -> Dictionary: {ok: true, png: PackedByteArray, sha256} or {ok: false, code}.
var fetch := Callable()
## func() -> Texture2D: this phone's own photo (null when none).
var own := Callable()
## func() -> String: this player's handle.
var self_handle := Callable()
var clock := Callable(Time, &"get_ticks_msec")
## How many pictures were asked for (tests).
var asked := 0

var _got := {}       # handle → {sha, texture (round), order (when it was asked for)}
var _asking := {}    # handle → the sha256 being asked for
var _failed := {}    # "handle|sha" → clock ms before which it is not asked again
var _own_source: Texture2D
var _own_round: Texture2D
var _generation := 0
var _order := 0

## The picture to draw for `handle` (cut round), or null for the stand-in head; asks the server when it has none of
## `sha` yet (arrived(handle) when it comes).
func texture(handle: String, sha: String) -> Texture2D:
	if handle == "": return null
	if self_handle.is_valid() and own.is_valid() and handle == str(self_handle.call()):
		var mine: Texture2D = own.call()
		if mine != null: return _round_own(mine)
	if sha == "": return null
	var got: Variant = _got.get(handle)
	if got != null and str(got.sha) == sha: return got.texture
	_ask(handle, sha)
	got = _got.get(handle)   # an answer already here (a cached transport answers at once) is not hidden by the older one
	return got.texture if got != null else null

## The picture shown for a member ({handle, avatar}) of the team or of an invitation.
func of(member: Dictionary) -> Texture2D:
	return texture(str(member.get("handle", "")), str(member.get("avatar", "")))

func clear() -> void:
	_generation += 1
	_got.clear()
	_asking.clear()
	_failed.clear()

func _round_own(source: Texture2D) -> Texture2D:
	if source != _own_source:
		_own_source = source
		_own_round = _small(AvatarPhoto.round_texture(source))
	return _own_round

func _ask(handle: String, sha: String) -> void:
	if not fetch.is_valid() or str(_asking.get(handle, "")) == sha: return
	var key := "%s|%s" % [handle, sha]
	if _failed.has(key) and int(clock.call()) < int(_failed[key]): return
	_asking[handle] = sha
	asked += 1
	_order += 1
	var order := _order
	var generation := _generation
	var r: Dictionary = await fetch.call(handle)
	if generation != _generation: return
	if str(_asking.get(handle, "")) == sha: _asking.erase(handle)
	var picture := _decode(r.get("png", PackedByteArray())) if r.get("ok") == true else null
	if picture == null:
		_failed[key] = int(clock.call()) + RETRY_MS
		return
	_failed.erase(key)
	# asked for later and answered first: this older answer is not put back over it
	var held: Variant = _got.get(handle)
	if held != null and int(held.order) > order: return
	_got.erase(handle)
	_got[handle] = {"sha": sha, "texture": picture, "order": order}
	while _got.size() > KEEP: _got.erase(_got.keys()[0])
	arrived.emit(handle)

static func _decode(bytes: Variant) -> Texture2D:
	if not (bytes is PackedByteArray) or (bytes as PackedByteArray).is_empty(): return null
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK or image.is_empty(): return null
	return _small(AvatarPhoto.round_texture(ImageTexture.create_from_image(image)))

## With mipmaps: the faces are 20–44 across, the photo 256 px.
static func _small(round: Texture2D) -> Texture2D:
	var image := round.get_image() if round != null else null
	if image == null or image.is_empty(): return round
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
