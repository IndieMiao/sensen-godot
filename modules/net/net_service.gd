extends Node
## 全局网络服务（autoload `Net`）：一个 ApiClient + 一个 FarmSession，App 启动时登录。
##
## 为什么是 Node 而不是 RefCounted：真实 HTTPRequest 需要挂在场景树里，autoload 正好是
## 一直在树里的节点。
##
## **测试与工具进程绝不自动联网**：headless 或带 gdUnit 参数时跳过 boot()。否则 396 条单测
## 每次启动都会去打线上服务器——慢、抖，还会在生产库里留下一堆匿名账号。

signal booted(logged_in: bool)
## 账号登录 / 登出后发出（SGODOT-135）。signed_in=false 表示回到游客只读身份。
signal account_changed(signed_in: bool)
## SEN-C-614: this sign-in was taken over (session_lost): everything online stops now — the social connection, the rooms,
## voice — and nothing reconnects. Once a sign-in.
signal session_replaced
## SEN-C-614: OK on the card: the account is gone from this phone and the scenes over the first page are taken off; the
## dynamic farm's map puts up its sign-in page.
signal replaced_confirmed
## SEN-C-749: the server answered 426 update_required: this build is older than the dynamic farm's minimum version. The
## whole-screen Update card is up (once; `url` the latest download address).
signal update_needed(url: String)
## SEN-C-761: the Update card came down by itself: a dynamic farm request sent after it came up succeeded (the minimum was
## lowered again). The rooms and the social connection come back.
signal update_cleared

const DEFAULT_BASE := "https://farm.sensenjoy.cn/v1"
const MOBILE_BASE := "https://farm.sensenjoy.cn/preview/journey/v1"
## 放一行 URL 就能把客户端指到别的服务器（局域网调试用），不用改代码重打包。
const SERVER_OVERRIDE := "user://server.txt"
## 动态农场正式包（C-98，C-101 起改用这个开关）才打开；它只连包里写死的正式地址，忽略 SERVER_OVERRIDE（C-116）。
const FIXED_SERVER_SETTING := "sensen/network/fixed_server"

var client: ApiClient
var session: FarmSession
var account := AccountSession.new()
## 测试注入的账号文件路径；真机用 AccountSession.PATH。
var account_path := AccountSession.PATH
var booting := false
var booted_once := false
var online_available := false
## 上次恢复账号时没能向服务器核实、按原样保留了本机账号的原因（C-110）："TRANSPORT"、"RATE_LIMITED"、
## "HTTP_503" 这类；核实通过、没有已存账号或账号被清掉时为空。
var restore_error := ""
## 上一次失去账号是因为在本机应用内删号（delete_account 成功）；登录、登出时清掉。动态农场从地块回到地图时据此说明（C-243）。
var deleted_here := false
## SEN-C-562: Avatar's saves follow the signed-in account (Avatar.use_account) on every sign-in, restore and sign-out.
## A test's injected transport (use_transport) turns it off, so a test's account leaves Avatar.user_id as the test set it.
var avatar_follows_account := true
## SEN-C-614 (the owner's SEN-C-609: one device per account, the last sign-in wins): the account signed in on another
## device — a realtime connection closed 4001 SESSION_REPLACED or 4003, or the server answered 401 UNAUTHENTICATED to this
## sign-in's token (ApiClient.unauthenticated; at launch too). session_lost() stops everything online once, removes the
## saved account file (a restart asks for a sign-in even if OK is never tapped) and puts up one card, REPLACED_LINE with
## REPLACED_OK; OK (or Android Back) clears the account and goes back to the sign-in page. `replaced` stays true until
## the next sign-in. Copy: PM's final words (SEN-C-45).
const REPLACED_LINE := "Signed in on another device."
const REPLACED_OK := "OK"
const REPLACED_CARD := "res://scenes/dynamic_farm/session_replaced_card.gd"
var replaced := false
## Why it was (SESSION_REPLACED, UNAUTHENTICATED), for the log; "" while not replaced.
var replaced_reason := ""
## The card while it is up, else null.
var replaced_card: CanvasLayer
var _replaced_done := false   # OK taken (once)
## SEN-C-749 (the server's minimum version, server/src/parcels/version_gate.ts): a dynamic farm request answered 426
## update_required (ApiClient.update_required) puts up one whole-screen card over everything, UPDATE_LINE with one primary
## UPDATE_OK and no body (copy: PM's final words, SEN-C-45). Update opens the server's download url (the latest one it
## sent); the card stays (P0's SYS-UPDATE does too) and Android Back does nothing while it is up. A new build is the way on,
## or the minimum lowered again (SEN-C-761: the card then comes down by itself, see below).
const UPDATE_LINE := "Update required"
const UPDATE_OK := "Update"
const UPDATE_CARD := "res://scenes/dynamic_farm/update_required_card.gd"
## The download url the server sent with its 426 ("" while none came).
var update_url := ""
## The card while it is up, else null.
var update_card: CanvasLayer
## Opens a url (tests replace it); ExternalLink.open by default (the app's one door to the browser).
var open_url := Callable()
## SEN-C-761: while the card is up nothing online reconnects (the rooms, the social connection: update_blocked()), and
## the card comes down by itself once a dynamic farm request sent after it came up succeeds — any of the game's own, or
## Net's check: GET UPDATE_CHECK_ROUTE (public, no sign-in, a few bytes while the rules are the same) on coming back to
## the front and every UPDATE_RECHECK_S while the card is up. A room whose handshake fails asks for the check too
## (check_update; a WebSocketPeer cannot tell a 426 from a lost network), at most once every UPDATE_CHECK_GAP_MS.
const UPDATE_CHECK_ROUTE := "/parcels/rules"
const UPDATE_RECHECK_S := 30.0
const UPDATE_CHECK_GAP_MS := 10000
## Tests: () -> int, monotonic ms (Time.get_ticks_msec by default).
var clock := Callable()
var _update_from := 0      # client.sent_requests when the card came up: only a request sent after it takes it down
var _checking := false
var _checked_ms := -UPDATE_CHECK_GAP_MS
var _recheck_left := 0.0
## Signing out, changing the password or deleting the account here: the server drops this phone's token (every token of
## the account for the last two) and closes its connections itself — not another device's sign-in (session_lost does
## nothing meanwhile).
var _own_change := 0

func _ready() -> void:
	client = ApiClient.new(base_url(), ApiClient.make_http_transport(self))
	client.unauthenticated = _on_unauthenticated
	client.update_required = _on_update_required
	client.update_lifted = _on_update_lifted
	set_process(false)   # SEN-C-761: only while the Update card is up
	session = FarmSession.new(client)
	# The P0 demo build (feature p0, SGODOT-232 D2) is a separate game on the P0 server: never sign in to Journey.
	if not is_test_process() and not OS.has_feature("p0"):
		call_deferred("boot")

static func is_test_process() -> bool:
	if bool(ProjectSettings.get_setting("sensen/network/online_qa", false)): return true
	# Desktop previews and screenshot tools render real UI without touching any server.
	if OS.get_environment("SENSEN_OFFLINE") == "1": return true
	if OS.is_debug_build() and (OS.has_feature("g3_device_qa") or OS.has_feature("journey_device_qa")):
		return true
	if DisplayServer.get_name() == "headless":
		return true
	for a in OS.get_cmdline_args():
		if str(a).to_lower().contains("gdunit"):
			return true
	return false

static func base_url() -> String:
	var fixed := bool(ProjectSettings.get_setting(FIXED_SERVER_SETTING, false))
	if not fixed and FileAccess.file_exists(SERVER_OVERRIDE):
		var s := FileAccess.get_file_as_string(SERVER_OVERRIDE).strip_edges()
		if s.begins_with("http"):
			return s.trim_suffix("/")
	# 手机包连 Journey 公开服务（domain 27）；根路径 /v1 是早期旧服，不支持当前农场生成。
	if OS.has_feature("mobile"):
		return str(ProjectSettings.get_setting("sensen/network/mobile_base_url", MOBILE_BASE)).trim_suffix("/")
	return str(ProjectSettings.get_setting("sensen/network/base_url", DEFAULT_BASE)).trim_suffix("/")

## 测试注入假传输；同时重建会话，丢掉上一次的 token 与状态。
func use_transport(t: Callable, p_base := "https://example.test/v1", p_account_path := "user://test_account.json") -> void:
	online_available = false
	client = ApiClient.new(p_base, t)
	client.unauthenticated = _on_unauthenticated
	client.update_required = _on_update_required
	client.update_lifted = _on_update_lifted
	session = FarmSession.new(client)
	account = AccountSession.new()
	account_path = p_account_path
	avatar_follows_account = false
	booted_once = false
	restore_error = ""
	_drop_replaced()
	_drop_update()

## 登录 + 取回已有农场（404 是正常的：新玩家还没建场）。返回是否登录成功。
func boot() -> bool:
	if booting:
		return false
	booting = true
	var ok := false
	ApiClient.debug_log("boot base=%s" % client.base_url)
	if account.load_saved(account_path):
		ok = await _resume_account()
	if not ok:
		ok = await session.login()
	if ok:
		# 已有农场就带回来；没有（404）也算 boot 成功，建场交给选地流程。
		await session.refresh()
		if session.has_farm(): await ensure_city(session.region_id)
		await _probe_online()
	booting = false
	booted_once = true
	if OS.is_debug_build():
		print("Farm connection: logged_in=", ok, " has_farm=", session.has_farm(), " result=", session.last_error_code)
	emit_signal("booted", ok)
	return ok

func logged_in() -> bool:
	return session != null and session.logged_in()

## 游客：只能浏览，建农场或任何写操作前要登录（决定 2）。
func is_guest() -> bool:
	return not account.signed_in()

## 启动时恢复已保存的账号会话。只有服务器明确回 401（token 失效）才清掉回游客；断网、限流、服务器
## 出错都保留本机账号先按账号进入，原因记在 restore_error 供界面提示（C-110）。
func _resume_account() -> bool:
	await session.adopt_account(account.token, account.player_id, account.user_id)
	_follow_account()
	var me := await AccountSession.me(client)
	if me.ok:
		restore_error = ""
		account.adopt(me.body, account_path)
		return true
	if int(me.status) != 401:
		restore_error = str(me.code) if not str(me.code).is_empty() else "HTTP_%d" % int(me.status)
		return true
	restore_error = ""
	account.clear(account_path)
	await session.forget_identity()
	_follow_account()
	return false

## 只读回本机已保存的账号 token（C-32）：给跳过 boot() 的隔离测试包用，不做匿名登录、不取农场、
## 不探测联机。调用方自己判断是否允许（动态农场内部测试包的 `sensen/dynamic_farm/account_restore`）。
func restore_saved_account() -> bool:
	if account.signed_in() and not client.token.is_empty():
		if restore_error.is_empty(): return true
		return await _resume_account() # The last check could not reach the server: ask again.
	restore_error = ""
	if not account.load_saved(account_path): return false
	return await _resume_account()

## 动态农场地图进场（C-32）：restore 时读回本机保存的账号 token。返回是否有可用的账号。
## 没有游客入口（C-146，所有者 11-25：“移除游客模式, 必须要注册/有账号才能玩”）：没有账号时不做匿名登录，
## 地图先要求登录或注册（dynamic_farm_map.gd）。
func dynamic_farm_sign_in(restore: bool) -> bool:
	return restore and await restore_saved_account()

## 联机只对账号开放：游客探测得到 401，online_available 保持 false。
func _probe_online() -> void:
	var capabilities := await client.request("GET", "/online/status")
	online_available = capabilities.is_success() and int(capabilities.json.get("protocol", 0)) == 1

## 城市数据不在本地（全球城市）就向服务端取一次并缓存（SGODOT-136）。返回 region 字典。
func ensure_city(city_id: String) -> Dictionary:
	if city_id.is_empty(): return {}
	var regions := FarmRegions.load_default()
	var known: Dictionary = regions.region(city_id) if regions else {}
	if not known.is_empty(): return known
	var r: ApiClient.Response = await client.request("GET", "/cities/%s" % city_id.uri_encode())
	if not r.is_success() or not r.json.get("city") is Dictionary: return {}
	return FarmRegions.remember_city(r.json.city)

## 注册 / 登录 / 重置成功后调用：换成账号身份并取回该账号的农场。
func sign_in_with(body: Dictionary) -> bool:
	if str(body.get("token", "")).is_empty() or str(body.get("user_id", "")).is_empty(): return false
	_drop_replaced()
	account.adopt(body, account_path)
	restore_error = ""
	deleted_here = false
	await session.adopt_account(account.token, account.player_id, account.user_id)
	_follow_account()
	await session.refresh()
	if session.has_farm(): await ensure_city(session.region_id)
	await _probe_online()
	account_changed.emit(true)
	return true

## 登出：撤销本设备 token，回到游客身份。guest_login=false 时不做匿名登录（动态农场包不用游客身份）。
func sign_out(guest_login := true) -> void:
	# SEN-C-614 (V-2170): the server drops this token and closes this phone's connections (4003) while the DELETE is
	# answered; requests still on their way with it come back 401. Signing out here is not another device: no card while
	# it is answered, and once the account is cleared nothing counts (session_lost needs a signed-in account).
	_own_change += 1
	if account.signed_in():
		await client.request("DELETE", "/auth/token")
	account.clear(account_path)
	_own_change -= 1
	restore_error = ""
	deleted_here = false
	await session.forget_identity()
	_follow_account()
	if guest_login: await session.login()
	online_available = false
	account_changed.emit(false)

## 删号成功后与登出同样回到游客；返回服务端结果供界面提示。guest_login=false 时不做匿名登录（动态农场包，C-243）。
func delete_account(password: String, guest_login := true) -> Dictionary:
	_own_change += 1
	var result := await AccountSession.delete_account(client, password)
	if result.ok:
		account.clear(account_path)
	_own_change -= 1
	if result.ok:
		deleted_here = true
		await session.forget_identity()
		_follow_account()
		if guest_login: await session.login()
		online_available = false
		account_changed.emit(false)
	return result

## SEN-C-614: the server said this sign-in is over (`why`: SESSION_REPLACED for 4001, UNAUTHENTICATED for 4003 or a 401).
## The first time for a signed-in account: everything online stops (session_replaced), the saved account file goes and
## the card comes up; true then. Later calls (every connection that drops with it, every request still answered 401) and
## calls with no account signed in do nothing.
## `token`: the one the connection or request carried ("" unknown); one from before a switch of account is not this
## sign-in's (changing the password here hands out a new one).
func session_lost(why := "SESSION_REPLACED", token := "") -> bool:
	if replaced or _own_change > 0 or not account.signed_in(): return false
	if not token.is_empty() and token != account.token: return false
	replaced = true
	replaced_reason = why
	print("SESSION_REPLACED ", JSON.stringify({"why": why}))
	AccountSession.new().clear(account_path)   # the file only: this account stays in memory until OK
	online_available = false
	var voice := get_node_or_null(^"/root/Voice")
	if voice != null and voice.has_method(&"leave"): voice.leave()
	session_replaced.emit()
	_show_replaced()
	return true

## A 401 UNAUTHENTICATED to a request: only one sent with this sign-in's token counts (a request sent before a switch
## of account carries the previous one).
func _on_unauthenticated(sent: String) -> void:
	if account.signed_in() and sent == account.token: session_lost("UNAUTHENTICATED", sent)

## Settings › Change password: the server's answer carries a new token (sign_in_with). Returns {ok, code, status, body}.
func change_password(current: String, next: String) -> Dictionary:
	_own_change += 1
	var result := await AccountSession.change_password(client, current, next)
	if result.ok: result.ok = await sign_in_with(result.body)
	_own_change -= 1
	return result

func _show_replaced() -> void:
	if is_instance_valid(replaced_card) or not is_inside_tree(): return
	replaced_card = load(REPLACED_CARD).new()
	replaced_card.confirmed.connect(confirm_replaced, CONNECT_ONE_SHOT)
	add_child(replaced_card)

## OK on the card: this phone is signed out (nothing is sent: the server already dropped the token), the scenes over
## the first page go (AppRouter.pop_to_root) and `replaced_confirmed` comes, for the map's sign-in page.
func confirm_replaced() -> void:
	if not replaced or _replaced_done: return
	_replaced_done = true
	if is_instance_valid(replaced_card): replaced_card.queue_free()
	replaced_card = null
	var was := account.token
	account.clear(account_path)
	restore_error = ""
	deleted_here = false
	# At launch the refused account was already let go (and Journey signed in as its guest meanwhile): only drop the
	# session while it still carries this account's token.
	if not was.is_empty() and client.token == was: await session.forget_identity()
	_follow_account()
	online_available = false
	account_changed.emit(false)
	var router := get_node_or_null(^"/root/AppRouter")
	if router != null and router.has_method(&"pop_to_root"): await router.pop_to_root()
	replaced_confirmed.emit()

## Android Back while a card is up (AppRouter.handle_back asks first): the Update card takes it and does nothing; the
## signed-in-elsewhere card's is the same as its OK. False with no card.
func take_back() -> bool:
	if is_instance_valid(update_card): return true
	if not is_instance_valid(replaced_card): return false
	replaced_card.confirm()
	return true

## SEN-C-749: a request answered 426 update_required with the server's download url: the Update card comes up (once), and
## its button opens the latest url the server sent.
func _on_update_required(url: String) -> void:
	if url != "": update_url = url
	if is_instance_valid(update_card) or not is_inside_tree(): return
	print("UPDATE_REQUIRED ", JSON.stringify({"url": update_url}))
	update_card = load(UPDATE_CARD).new()
	update_card.update.connect(open_update)
	add_child(update_card)
	_update_from = client.sent_requests if client != null else 0
	_recheck_left = UPDATE_RECHECK_S
	set_process(true)
	update_needed.emit(update_url)

## SEN-C-761: the Update card is up: nothing online (re)connects meanwhile.
func update_blocked() -> bool:
	return is_instance_valid(update_card) and not update_card.is_queued_for_deletion()

## SEN-C-761: a dynamic farm request succeeded; one sent after the card came up takes it down (an answer to one sent
## before, arriving late, says nothing of the minimum now).
func _on_update_lifted(number: int) -> void:
	if not update_blocked() or number <= _update_from: return
	print("UPDATE_CLEARED ", JSON.stringify({"url": update_url}))
	update_card.queue_free()
	update_card = null
	set_process(false)
	update_cleared.emit()

## SEN-C-761: asks the server whether this build is still refused (UPDATE_CHECK_ROUTE): a 426 puts the card up, a success
## takes it down (both through the client's callbacks). One at a time; not again within UPDATE_CHECK_GAP_MS unless `now`.
func check_update(now := false) -> void:
	if _checking or client == null: return
	var at := _now_ms()
	if not now and at - _checked_ms < UPDATE_CHECK_GAP_MS: return
	_checked_ms = at
	_checking = true
	var have := str(load("res://modules/dynamic_farm/parcel_rules_source.gd").version())
	await client.request("GET", "%s?have=%s" % [UPDATE_CHECK_ROUTE, have.uri_encode()])
	_checking = false

func _process(delta: float) -> void:
	if not update_blocked():
		set_process(false)
		return
	_recheck_left -= delta
	if _recheck_left <= 0.0:
		_recheck_left = UPDATE_RECHECK_S
		check_update(true)

func _notification(what: int) -> void:
	# SEN-C-761: back in front with the card up: ask at once whether the minimum still holds. Deferred: the
	# notification is still being propagated down the tree, so the transport could not add its HTTPRequest under Net
	# now ("Parent node is busy setting up children") and the check would never go out (V-2741).
	if what == NOTIFICATION_APPLICATION_RESUMED and update_blocked(): check_update.call_deferred(true)

func _now_ms() -> int:
	return int(clock.call()) if clock.is_valid() else Time.get_ticks_msec()

## SEN-C-761: only an https address goes to the browser; anything else (http, a scheme of its own, junk) opens nothing.
static func safe_update_url(url: String) -> bool:
	var u := url.strip_edges()
	return u.to_lower().begins_with("https://") and u.length() > 8 and not u.contains(" ")

## Update on the card: the download url in the browser (or the store page it points to); the card stays. An address
## that is not https opens nothing (SEN-C-761); the card stays all the same.
func open_update() -> void:
	if update_url == "": return
	if not safe_update_url(update_url):
		print("UPDATE_URL_REFUSED ", JSON.stringify({"url": update_url.left(200)}))
		return
	var u := update_url.strip_edges()
	if open_url.is_valid(): open_url.call(u)
	else: ExternalLink.open(u)

## A test's fresh transport: no card, no url.
func _drop_update() -> void:
	update_url = ""
	if is_instance_valid(update_card): update_card.queue_free()
	update_card = null
	_update_from = 0
	_checking = false
	_checked_ms = -UPDATE_CHECK_GAP_MS
	set_process(false)

## A new sign-in (or a test's fresh transport): the previous one's card and state go.
func _drop_replaced() -> void:
	replaced = false
	replaced_reason = ""
	_replaced_done = false
	if is_instance_valid(replaced_card): replaced_card.queue_free()
	replaced_card = null

## SEN-C-562: the account's own saved look (Avatar.use_account), not the previous account's; signed out: the signed-out one.
## SEN-C-574: called once the session has switched (adopt_account / forget_identity): a request sent before still goes
## with the previous account's token and is asked for the previous account (its answer is dropped: Avatar.is_current_user),
## and the room joined with the previous token is not sent the next account's look meanwhile (OnlineSpace).
func _follow_account() -> void:
	if not avatar_follows_account: return
	var avatar := get_node_or_null("/root/Avatar")
	if avatar != null and avatar.has_method("use_account"):
		avatar.use_account(str(account.user_id) if account.signed_in() else "")

## 同城可访问的农场列表。返回 {ok, count, entries, error}。
func nearby(region_id: String) -> Dictionary:
	var r: ApiClient.Response = await client.request("GET", "/nearby?region_id=%s" % region_id.uri_encode())
	if not r.is_success():
		return {"ok": false, "count": 0, "entries": [], "error": r.error if not r.ok else str(r.json.get("code", r.status))}
	return {"ok": true, "count": int(r.json.get("count", 0)), "entries": r.json.get("entries", []), "error": ""}

## 某座农场的访客快照。返回 {ok, snapshot, status, error}。
func snapshot(farm_id: String) -> Dictionary:
	var r: ApiClient.Response = await client.request("GET", "/farms/%s/snapshot" % farm_id.uri_encode())
	if not r.is_success():
		return {"ok": false, "snapshot": {}, "status": r.status, "error": r.error if not r.ok else str(r.json.get("code", r.status))}
	return {"ok": true, "snapshot": r.json, "status": r.status, "error": ""}
