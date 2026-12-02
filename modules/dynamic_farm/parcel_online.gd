extends RefCounted
## The dynamic farm's room connection (C-329; the server is C-326's, docs/plans/C-326.md): P0's room client (P0Online,
## OnlineCrowd) on the dynamic farm's own address, `/v1/parcels/online` under the API's base, with the sign-in token as
## `authorization: Bearer` and the player's look. The rooms are the pier's `df-pier:aquatic_park` and the Washington Square
## room's `df-post:washington_square` (assets/farm/data/dynamic_farm.json `online`). Shown only: nothing in a room touches
## the parcel save; what one catches is still each player's own command on their own save (parcels/fishing.ts).

const PATH := "/parcels/online"
const PIER_ROOM := "df-pier:aquatic_park"

## A room connection for this API client (Net.client: its base ending in /v1 and its sign-in token), not yet started; null
## without a client or a token (signed out, or a farm saved on this device), where the scene stays one player's.
static func open(client: ApiClient) -> P0Online:
	if client == null or client.token.strip_edges() == "" or client.base_url.strip_edges() == "": return null
	var o := P0Online.new()
	o.url = P0Online.ws_url(client.base_url, PATH)
	o.bearer = client.token
	o.appearance = OnlineAppearance.payload(Avatar.load_outfit())
	return o

## The API client behind a parcel save (the remote store's), or null (the local stand-in has none).
static func client_of(store: RefCounted) -> ApiClient:
	if store == null or not "client" in store: return null
	return store.get("client") as ApiClient

## The name over another player's head (C-327 D-819): the name they chose, never translated; without one P0's default,
## `Traveller` and the first four of their handle.
static func tag_text(member: Dictionary) -> String:
	var chosen := str(member.get("name", "")).strip_edges()
	return chosen if chosen != "" else L10n.format_text("Traveller %s", str(member.get("player", "")).substr(0, 4))
