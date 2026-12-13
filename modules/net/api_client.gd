class_name ApiClient
extends RefCounted
## 服务端 HTTP 封装。**不做重试策略以外的任何判断**：状态码与 JSON 原样返回，
## 由 FarmSession 决定怎么处理。
##
## 为什么可注入 transport：真实 HTTPRequest 需要场景树、需要网络、慢且不稳定。
## 把「发一次请求」抽成一个 Callable，单测就能覆盖 409/422/超时/断线这些真网络里
## 很难稳定复现的分支（仓库里此前零 HTTPRequest 用例，没有现成模式可抄）。

const DEFAULT_BASE := "https://farm.sensenjoy.cn/v1"
const TIMEOUT_S := 10.0
const AUTH_TIMEOUT_S := 30.0
const INSTALL_KEY_PATH := "user://install_key.txt"

## 一次请求的结果。`ok` 只表示**传输层**成功；业务失败（4xx/5xx）时 ok 仍为 true，
## 看 `status` 与 `json.code`。
class Response extends RefCounted:
	var ok := false        ## 传输层是否拿到了响应
	var status := 0
	var json: Dictionary = {}
	var error := ""

	func _init(p_ok := false, p_status := 0, p_json: Dictionary = {}, p_error := "") -> void:
		ok = p_ok
		status = p_status
		json = p_json
		error = p_error

	func is_success() -> bool:
		return ok and status >= 200 and status < 300

var base_url := DEFAULT_BASE
var token := ""
## transport.call(method, url, headers, body_text) -> Response
var transport: Callable
## SEN-C-614: called with the token a request carried when the server answers it 401 UNAUTHENTICATED: that token is no
## longer good (the account signed in on another device). Requests without a token and the /auth/ routes (Sign out sends
## this phone's own token to be revoked) are left out. Net decides what it means (NetService.session_lost).
var unauthenticated := Callable()
## SEN-C-749: this build's versionCode, sent as `x-df-version` on every request (the dynamic farm server's minimum version,
## server/src/parcels/version_gate.ts). The package build stages it (VERSION_SETTING); 0 (the editor, desktop, tests) sends none.
var version := build_version()
## SEN-C-749: called with the download url when the server answers 426 {code: "update_required", url}: this build is older
## than the server's minimum. Net puts up the whole-screen Update card (NetService._on_update_required).
var update_required := Callable()
## SEN-C-761: called with a request's number (see sent_requests) when a dynamic farm request (/parcels…) succeeded: the
## minimum version let this build through. Net takes the Update card down for one sent after the card came up.
var update_lifted := Callable()
## SEN-C-761: requests this client has sent, counting up; each one is numbered when it goes out (before its answer).
var sent_requests := 0

const VERSION_HEADER := "x-df-version"
## Written by tools/android/dynamic_farm_export.py into the dynamic farm packages: the Android preset's version/code.
const VERSION_SETTING := "sensen/dynamic_farm/version_code"

## This build's versionCode from the package's staged setting; 0 when there is none.
static func build_version() -> int:
	var v = ProjectSettings.get_setting(VERSION_SETTING, 0)
	return maxi(0, int(v)) if (v is int or v is float) else 0

## The versionCode header for the dynamic farm's requests and connection handshakes (none for 0).
static func version_headers(p_version: int) -> PackedStringArray:
	return PackedStringArray(["%s: %d" % [VERSION_HEADER, p_version]]) if p_version > 0 else PackedStringArray()

func _init(p_base_url := DEFAULT_BASE, p_transport := Callable()) -> void:
	base_url = p_base_url
	transport = p_transport

## 首装生成 128 位随机安装密钥并持久化；之后复用。
##
## 用随机密钥而不是设备 ID：可猜的设备标识意味着任何人都能登进别人的账号
## （服务端 spec §7.1 同一条理由）。
static func install_key() -> String:
	if FileAccess.file_exists(INSTALL_KEY_PATH):
		var existing := FileAccess.get_file_as_string(INSTALL_KEY_PATH).strip_edges()
		if existing.length() == 32:
			return existing
	var bytes := Crypto.new().generate_random_bytes(16)
	var key := bytes.hex_encode()
	var f := FileAccess.open(INSTALL_KEY_PATH, FileAccess.WRITE)
	if f:
		f.store_string(key)
		f.close()
	return key

## 协程：真实 HTTP 传输是异步的，调用方一律 `await`。
## FakeTransport 是同步的——`await` 一个非协程值会立刻返回，所以单测不受影响。
## G1-B 曾把这里写成同步，结果昨天 e2e 只能绕开 FarmSession 直接打传输层才跑通。
func request(method: String, path: String, body: Variant = null) -> Response:
	# 没有 body 不声明 JSON：服务端把空 JSON body 当错误，登出的 DELETE 曾因此 400、会话没撤销（C-174）。
	var headers := PackedStringArray() if body == null else PackedStringArray(["content-type: application/json"])
	if not token.is_empty():
		headers.append("authorization: Bearer %s" % token)
	headers.append_array(version_headers(version))
	var text := "" if body == null else JSON.stringify(body, "", true, true)
	if not transport.is_valid():
		return Response.new(false, 0, {}, "no transport")
	var sent := token
	sent_requests += 1
	var number := sent_requests
	var r = await transport.call(method, base_url + path, headers, text)
	var response: Response = r if r is Response else Response.new(false, 0, {}, "bad transport result")
	if response.ok and response.status == 401 and str(response.json.get("code", "")) == "UNAUTHENTICATED" \
			and not sent.is_empty() and not path.begins_with("/auth/") and unauthenticated.is_valid():
		unauthenticated.call(sent)
	if response.ok and response.status == 426 and str(response.json.get("code", "")) == "update_required" and update_required.is_valid():
		update_required.call(str(response.json.get("url", "")))
	elif response.is_success() and path.begins_with("/parcels") and update_lifted.is_valid():
		update_lifted.call(number)
	return response

const DEBUG_LOG := "user://net_debug.log"

## 手机 debug 包的网络失败记到 user://net_debug.log，便于用 devicectl 拉回来看（iOS 上 print 取不到）。
static func debug_log(line: String) -> void:
	if not (OS.is_debug_build() and OS.has_feature("mobile")): return
	var f := FileAccess.open(DEBUG_LOG, FileAccess.READ_WRITE if FileAccess.file_exists(DEBUG_LOG) else FileAccess.WRITE)
	if f == null: return
	if f.get_length() > 200_000: return
	f.seek_end()
	f.store_line("%s %s" % [Time.get_datetime_string_from_system(), line])
	f.close()

## 真实传输：需要一个在场景树里的 Node 来挂 HTTPRequest。
##
## 超时按正常帧计（C-263）：引擎 HTTPRequest 只在每帧推进连接，自带的超时计时器却把一帧卡住的整段时间都算上。
## 转场时一帧卡 12 s 就超过 10 s，计时先到、请求根本没发出去，服务端零请求（C-256#9）。这里改用 P0HttpRequest
## （SGODOT-370 同一问题）：关掉引擎计时器，每帧最多计 0.25 s，卡顿只算一个慢帧，卡完请求照常发出、照常收回包；
## 服务端真不回时，正常帧累计满 TIMEOUT_S（/auth/ 为 AUTH_TIMEOUT_S）仍以 RESULT_TIMEOUT 失败，错误串不变。
## 这里不重试：写请求（送东西、结算）只发一次，各场景已有的重试不受影响。wait_s / auth_wait_s 只给测试缩短等待。
static func make_http_transport(host: Node, wait_s := TIMEOUT_S, auth_wait_s := AUTH_TIMEOUT_S) -> Callable:
	return func(method: String, url: String, headers: PackedStringArray, body: String) -> Response:
		# Sign-in runs right after a system sheet closes and often over a slow VPN; give it longer (vivo 2026-09-29).
		var req := P0HttpRequest.new(auth_wait_s if "/auth/" in url else wait_s)
		host.add_child(req)
		var verb := HTTPClient.METHOD_GET
		match method:
			"POST": verb = HTTPClient.METHOD_POST
			"DELETE": verb = HTTPClient.METHOD_DELETE
			"PUT": verb = HTTPClient.METHOD_PUT
		var err := req.send(url, headers, verb, body)
		if err != OK:
			req.queue_free()
			debug_log("%s %s request() err=%d" % [method, url, err])
			return Response.new(false, 0, {}, "request failed: %d" % err)
		var result: Array = await req.request_completed
		req.queue_free()
		# result = [result_code, response_code, headers, body]
		if int(result[0]) != HTTPRequest.RESULT_SUCCESS:
			debug_log("%s %s transport result=%d" % [method, url, int(result[0])])
			return Response.new(false, 0, {}, "transport error: %d" % int(result[0]))
		var parsed = JSON.parse_string((result[3] as PackedByteArray).get_string_from_utf8())
		return Response.new(true, int(result[1]), parsed if parsed is Dictionary else {}, "")
