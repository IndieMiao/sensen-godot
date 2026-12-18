extends GdUnitTestSuite
## MapBridge 定位契约：接口必须存在且默认空转。
## 桌面没有定位实现，直接继承基类空转，场景靠 3 秒超时回落默认点——
## 抽象层不能因为某个平台没实现就在场景里写 if platform。
## SEN-C-884: iOS has its own (MapUnderlay.swift's LOC), as Android's startLocation.
## SEN-C-890: and answers it LOC|denied, never asking for location (q(319)), as Android's packages without the permission.

class Recording extends MapBridgeIOS:
	var sent: Array = []
	func _send(s: String) -> void: sent.append(s)

func test_base_bridge_exposes_location_contract() -> void:
	var b := MapBridge.new()
	assert_bool(b.has_signal("location_update")).is_true()
	assert_bool(b.has_method("start_location")).is_true()
	b.start_location() # 默认实现必须安全空转，不抛错

func test_ios_bridge_asks_native_and_again_until_it_answers() -> void:
	var b := Recording.new()
	b.start_location()
	assert_array(b.sent).contains_exactly(["LOC"])
	# The listener starts after Godot's first frames: LOC goes again with CREATE's repeats until native answers.
	b.sent.clear()
	for i in MapBridgeIOS.CREATE_RESEND_FRAMES: b.poll()
	assert_array(b.sent).contains(["LOC"])
	b._on_location_packet("LOC|pending")
	b.sent.clear()
	for i in MapBridgeIOS.CREATE_RESEND_FRAMES: b.poll()
	assert_array(b.sent).not_contains(["LOC"])

func test_ios_fix_becomes_location_update() -> void:
	var b := Recording.new()
	var got := []
	b.location_update.connect(func(lat: float, lng: float, acc: float): got.append([lat, lng, acc]))
	b.start_location()
	b._on_location_packet("LOC|37.8008000|-122.4103000|35.0")
	assert_int(got.size()).is_equal(1)
	assert_float(got[0][0]).is_equal_approx(37.8008, 1e-6)
	assert_float(got[0][1]).is_equal_approx(-122.4103, 1e-6)
	assert_float(got[0][2]).is_equal(35.0)
	# Denied or not yet known: no position, and a later start_location asks again.
	b._on_location_packet("LOC|denied")
	b._on_location_packet("LOC|pending")
	b._on_location_packet("LOC|x|y|z")
	assert_int(got.size()).is_equal(1)
	b.sent.clear()
	b.start_location()
	assert_array(b.sent).contains_exactly(["LOC"])

## SEN-C-890: native answers denied: the resends end and no position comes.
func test_ios_denied_ends_the_resends_without_a_position() -> void:
	var b := Recording.new()
	var got := []
	b.location_update.connect(func(lat: float, lng: float, acc: float): got.append([lat, lng, acc]))
	b.start_location()
	b._on_location_packet("LOC|denied")
	b.sent.clear()
	for i in MapBridgeIOS.CREATE_RESEND_FRAMES: b.poll()
	assert_array(b.sent).not_contains(["LOC"])
	assert_int(got.size()).is_equal(0)

## V-3189: a negative accuracy is iOS's invalid fix, not a position of 0 metres.
func test_ios_invalid_fix_is_no_position() -> void:
	var b := Recording.new()
	var got := []
	b.location_update.connect(func(lat: float, lng: float, acc: float): got.append([lat, lng, acc]))
	b.start_location()
	b._on_location_packet("LOC|37.8008000|-122.4103000|-1.0")
	b._on_location_packet("LOC|37.8008000|-122.4103000|")
	assert_int(got.size()).is_equal(0)
	b._on_location_packet("LOC|37.8008000|-122.4103000|0.0")
	assert_int(got.size()).is_equal(1)

## SEN-C-890: MapUnderlay.swift (both iOS packages) answers LOC with denied and has no way to ask for location or read it.
func test_ios_native_never_asks_for_location() -> void:
	var swift := FileAccess.get_file_as_string("res://tools/ios/MapUnderlay.swift")
	assert_str(swift).contains('case "LOC":')
	var answer := swift.substr(swift.find('case "LOC":'))
	answer = answer.substr(0, answer.find("default:"))
	assert_str(answer).contains('"LOC|denied"')
	for api in ["CLLocationManager", "requestWhenInUseAuthorization", "requestAlwaysAuthorization",
			"startUpdatingLocation", "requestLocation"]:
		assert_bool(swift.contains(api)).override_failure_message(api + " in MapUnderlay.swift").is_false()
