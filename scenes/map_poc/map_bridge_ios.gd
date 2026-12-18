class_name MapBridgeIOS
extends MapBridge
## iOS 实现：本机 UDP 回环 → MapUnderlay.swift（监听 127.0.0.1:46464）。
## PoC 形态：Mapbox v11 是纯 Swift API，正式化时迁 GDExtension/插件；
## 协议见 tools/ios/MapUnderlay.swift 头注释。
## 可靠性：UDP 丢包无害——CAM 每帧幂等重发；CREATE 在收到 READY 前周期重发
## （Swift 侧监听器启动晚于 Godot _ready，首发必然落空）；LOC 同理，在原生侧答复前周期重发。
## SEN-C-885: the parcel layers (ParcelMapController.swift), as MapBridgeAndroid's: their commands wait for READY (the map
## exists then) and go in order; longer than PART_BYTES they go, and come back, as PART|id|index|count|bytes.

const PORT := 46464
const CREATE_RESEND_FRAMES := 30

var _udp := PacketPeerUDP.new()
var _ratio := 1.0
var _pending_create := ""
var _got_ready := false
var _frames := 0
var _locale := "zh_CN"
var _city_style := false
## SEN-C-884: start_location asked and native has not answered yet (LOC is resent like CREATE).
var _location_asked := false
## POIS 回包按 request_id 收集分包：{id: {"parts": n, "chunks": {index: features}}}。
var _poi_parts: Dictionary = {}
## Loopback datagrams stay under ~7 KB, as POIS's parts.
const PART_BYTES := 7000
## At most this many PARTs a frame: native reads on the main thread too, so a long batch is spread over frames rather
## than left whole in the socket's buffer.
const PARTS_PER_FRAME := 16
var _part_serial := 0
## PARTs not sent yet, in order; parcel commands after them wait behind them.
var _outbox: Array[PackedByteArray] = []
## The native answer being put back together: {"id", "count", "chunks": {index: bytes}}.
var _incoming: Dictionary = {}
## Parcel commands sent before READY, in order.
var _parcel_queue := PackedStringArray()
var _parcel_generation: int = -1
var _parcel_style: int = -1
var _parcel_request: int = -1
var _parcel_active := false
var _occlusion := ""

func _init() -> void:
	_udp.connect_to_host("127.0.0.1", PORT)
	_ratio = maxf(DisplayServer.screen_get_scale(), 1.0) # READY 前的合理默认

static func format_cam(lat: float, lng: float, zoom: float, bearing: float, pitch: float) -> String:
	return "CAM|%.7f|%.7f|%.3f|%.2f|%.2f" % [lat, lng, zoom, bearing, pitch]

func create_map(token: String, lat: float, lng: float, zoom: float) -> void:
	_pending_create = "CREATE|%s|%.7f|%.7f|%.3f" % [token, lat, lng, zoom]
	_got_ready = false
	_send(_pending_create)

func set_camera(lat: float, lng: float, zoom: float, bearing: float, pitch: float) -> void:
	_send(format_cam(lat, lng, zoom, bearing, pitch))

func set_map_visible(visible: bool) -> void:
	if not visible and _parcel_active:
		clear_parcel_layers(_parcel_generation)
	_send("VIS|%d" % (1 if visible else 0))

## The window's colour while the map is hidden (Android's setMapOcclusionColor); sent again with LANG's repeats.
func set_map_occlusion_color(rgb: String) -> bool:
	if RegEx.create_from_string("^#[0-9a-fA-F]{6}$").search(rgb) == null: return false
	_occlusion = rgb
	_send("OCCLUDE|" + rgb)
	return true

func supports_surface_opacity() -> bool:
	return true

## Nothing to switch on iOS: the Godot view stays see-through and draws opaque itself once the scene's viewport is not
## transparent; the map under it is hidden with its scene (set_map_visible).
func set_godot_surface_opaque(_opaque: bool) -> bool:
	return true

func set_language(locale: String) -> void:
	_locale = locale
	_send("LANG|" + _locale)

## The city colours, as Android's (CityMapView turns them on): sent again with LANG, so one sent before the listener
## was up still lands (SGODOT-356).
func set_city_style(enabled: bool) -> void:
	_city_style = enabled
	_send(city_style_packet(enabled))

func hide_place_icons() -> void:
	_send("PLACES|0")

static func city_style_packet(enabled: bool) -> String:
	return "CITYSTYLE|%d" % (1 if enabled else 0)

func get_pixel_ratio() -> float:
	return _ratio

func has_mapbox() -> bool:
	return _got_ready   # the map is up (周瑜 on #309)

func poll() -> void:
	_frames += 1
	if _frames % CREATE_RESEND_FRAMES == 0:
		_send("LANG|" + _locale)
		_send(MapUsage.telem_packet())   # Map data's switch, again: a TELEM sent before the listener was up is lost (周瑜 on #309)
		_send(city_style_packet(_city_style))
		if not _occlusion.is_empty(): _send("OCCLUDE|" + _occlusion)
	if not _got_ready and not _pending_create.is_empty() \
			and _frames % CREATE_RESEND_FRAMES == 0:
		_send(_pending_create)
	if _location_asked and _frames % CREATE_RESEND_FRAMES == 0:
		_send("LOC")
	_drain_outbox()
	while _udp.get_available_packet_count() > 0:
		_on_packet(_udp.get_packet())

func _drain_outbox() -> void:
	var n := mini(_outbox.size(), PARTS_PER_FRAME)
	for i in n: _put_packet(_outbox[i])
	_outbox = _outbox.slice(n)

func _on_packet(bytes: PackedByteArray) -> void:
	if _is_part(bytes):
		bytes = _on_part(bytes)
		if bytes.is_empty(): return
	var s := bytes.get_string_from_utf8()
	if s.begins_with("POIS|"):
		_on_pois_packet(s)
	elif s.begins_with("LOC|"):
		_on_location_packet(s)
	elif s.begins_with("READY|"):
		_ratio = maxf(float(s.get_slice("|", 1)), 1.0)
		_got_ready = true
		_send(MapUsage.telem_packet())
		map_ready.emit()
		_flush_parcels()
	elif s.begins_with("PREADY|"):
		var p := s.split("|", true, 3)
		if p.size() == 4: _on_parcel_ready(int(p[1]), int(p[2]), p[3])
	elif s.begins_with("PRESULT|"):
		var p := s.split("|", true, 4)
		if p.size() == 5: _on_parcel_result(int(p[1]), int(p[2]), int(p[3]), p[4])
	elif s.begins_with("PERROR|"):
		var p := s.split("|", true, 3)
		if p.size() == 4: _on_parcel_error(int(p[1]), int(p[2]), p[3])

func request_pois(request_id: int) -> void:
	_send("POIS|%d" % request_id)

## SEN-C-884: as Android's startLocation. SEN-C-890: MapUnderlay takes no location (as Android's packages, without the
## permission) and answers LOC|denied; nothing comes and the scene falls back after its timeout.
func start_location() -> void:
	_location_asked = true
	_send("LOC")

## LOC|lat|lng|accuracy (metres) → location_update; LOC|pending or LOC|denied only end the resends.
## A negative accuracy is iOS's invalid fix (V-3189): no position, not one of 0 metres.
func _on_location_packet(s: String) -> void:
	_location_asked = false
	var p := s.split("|")
	if p.size() < 4 or not p[1].is_valid_float() or not p[2].is_valid_float(): return
	if not p[3].is_valid_float() or float(p[3]) < 0.0: return
	location_update.emit(float(p[1]), float(p[2]), float(p[3]))

## 原生侧把一次查询拆成 POIS|id|part|parts|{json}；收齐后合并成一次 pois_received。
func _on_pois_packet(s: String) -> void:
	var head := s.split("|", true, 4)
	if head.size() < 5: return
	var id := int(head[1])
	var index := int(head[2])
	var parts := maxi(1, int(head[3]))
	var body = JSON.parse_string(head[4])
	if not body is Dictionary: return
	# A newer request supersedes older partial answers.
	for old in _poi_parts.keys():
		if int(old) < id: _poi_parts.erase(old)
	var entry: Dictionary = _poi_parts.get(id, {"parts": parts, "chunks": {}, "error": ""})
	entry.chunks[index] = body.get("features", [])
	if body.has("error"): entry.error = str(body.error)
	_poi_parts[id] = entry
	if entry.chunks.size() < int(entry.parts): return
	_poi_parts.erase(id)
	var features := []
	for i in int(entry.parts): features.append_array(entry.chunks.get(i, []))
	var result := {"features": features}
	if not str(entry.error).is_empty(): result.error = entry.error
	pois_received.emit(id, JSON.stringify(result))

func _send(s: String) -> void:
	_put_packet(s.to_utf8_buffer())

func _put_packet(bytes: PackedByteArray) -> void:
	_udp.put_packet(bytes)

## One message, in PARTs if it is long; behind any PARTs still waiting, so the commands keep their order.
func _send_long(s: String) -> void:
	var bytes := s.to_utf8_buffer()
	if bytes.size() <= PART_BYTES:
		if _outbox.is_empty(): _send(s)
		else: _outbox.append(bytes)
		return
	_part_serial += 1
	var count := ceili(bytes.size() / float(PART_BYTES))
	for index in count:
		var packet := ("PART|%d|%d|%d|" % [_part_serial, index, count]).to_utf8_buffer()
		packet.append_array(bytes.slice(index * PART_BYTES, (index + 1) * PART_BYTES))
		_outbox.append(packet)
	_drain_outbox()

static func _is_part(bytes: PackedByteArray) -> bool:
	return bytes.size() > 5 and bytes.slice(0, 5).get_string_from_ascii() == "PART|"

## One PART of a native answer; the whole answer's bytes once every part is in, else empty. A newer answer replaces one
## whose parts were lost.
func _on_part(bytes: PackedByteArray) -> PackedByteArray:
	var bars: Array[int] = []
	for i in mini(bytes.size(), 64):
		if bytes[i] == 124: # '|'
			bars.append(i)
			if bars.size() == 4: break
	if bars.size() < 4: return PackedByteArray()
	var head := bytes.slice(0, bars[3]).get_string_from_ascii().split("|")
	var id := int(head[1])
	var index := int(head[2])
	var count := int(head[3])
	if count < 1 or count > 4096 or index < 0 or index >= count: return PackedByteArray()
	if _incoming.get("id", -1) != id or _incoming.get("count", -1) != count:
		_incoming = {"id": id, "count": count, "chunks": {}}
	_incoming.chunks[index] = bytes.slice(bars[3] + 1)
	if _incoming.chunks.size() < count: return PackedByteArray()
	var whole := PackedByteArray()
	for i in count: whole.append_array(_incoming.chunks[i])
	_incoming = {}
	return whole


## The parcel commands wait for READY: before it native has no map to put them on.
func _send_parcel(s: String) -> void:
	if _got_ready:
		_send_long(s); return
	# New sources replace everything queued for older generations.
	if s.begins_with("PSRC|"): _parcel_queue.clear()
	_parcel_queue.append(s)

func _flush_parcels() -> void:
	var queued := _parcel_queue
	_parcel_queue = PackedStringArray()
	for s in queued: _send_long(s)

func supports_parcels() -> bool:
	return true

func set_parcel_sources(generation: int, config_json: String) -> void:
	# Every source/dataset/scene replacement gets a new generation, including retries.
	if generation <= _parcel_generation or generation <= 0:
		parcel_error.emit(generation, 0, "invalid_generation")
		return
	_parcel_generation = generation
	_parcel_style = -1
	_parcel_request = -1
	_parcel_active = true
	_send_parcel("PSRC|%d|%s" % [generation, config_json])

func query_parcel_at(request_id: int, generation: int, point: Vector2) -> void:
	if not _parcel_active or generation != _parcel_generation: return
	if request_id <= _parcel_request:
		parcel_error.emit(generation, maxi(_parcel_style, 0), "invalid_request_id")
		return
	_parcel_request = request_id
	_send_parcel("PQUERY|%d|%d|%.6f|%.6f" % [request_id, generation, point.x, point.y])

func set_parcel_states(generation: int, batch_json: String) -> void:
	if _parcel_active and generation == _parcel_generation:
		_send_parcel("PSTATES|%d|%s" % [generation, batch_json])

func set_parcel_claims(generation: int, claims_json: String) -> void:
	if _parcel_active and generation == _parcel_generation:
		_send_parcel("PCLAIMS|%d|%s" % [generation, claims_json])

func set_parcel_building_highlight(generation: int, key: String, parcel_id := "") -> void:
	if _parcel_active and generation == _parcel_generation:
		# The key is native's own (a UUID) and parcel ids are p-…: neither holds a '|'.
		_send_parcel("PHL|%d|%s|%s" % [generation, key.replace("|", ""), parcel_id.replace("|", "")])

func set_starter_zone(generation: int, zone_json: String) -> void:
	if _parcel_active and generation == _parcel_generation:
		_send_parcel("PZONE|%d|%s" % [generation, zone_json])

func set_parcel_miniatures(generation: int, miniatures_json: String) -> void:
	if _parcel_active and generation == _parcel_generation:
		_send_parcel("PMINI|%d|%s" % [generation, miniatures_json])

func clear_parcel_layers(generation: int) -> void:
	if not _parcel_active or generation != _parcel_generation: return
	# Invalidate first: answers already on their way must not revive the departed scene.
	_parcel_active = false
	_parcel_request = -1
	_send_parcel("PCLEAR|%d" % generation)

func _accept_parcel_event(generation: int, style_generation: int) -> bool:
	if not _parcel_active or generation != _parcel_generation or style_generation < _parcel_style:
		return false
	_parcel_style = style_generation
	return true

func _on_parcel_ready(generation: int, style_generation: int, payload: String) -> void:
	if _accept_parcel_event(generation, style_generation):
		parcel_ready.emit(generation, style_generation, payload)

func _on_parcel_result(request_id: int, generation: int, style_generation: int, payload: String) -> void:
	if request_id == _parcel_request and _accept_parcel_event(generation, style_generation):
		parcel_query_result.emit(request_id, generation, style_generation, payload)

func _on_parcel_error(generation: int, style_generation: int, code: String) -> void:
	if _accept_parcel_event(generation, style_generation):
		parcel_error.emit(generation, style_generation, code)
