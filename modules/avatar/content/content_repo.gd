class_name ContentRepo
extends RefCounted

## 分发接缝（SEN-C-427）：内置部件恒可用；按需资源包里的部件（SEN-C-429）要等它的包挂上才可用——编辑器里包就在
## 工程里，所以也恒可用。fetch() 经自动加载 Packs（SEN-C-425）下载、检查并挂载整个包。

## (pack: String) -> Dictionary，同 Packs.ensure_pack 的结果；不设就用自动加载 Packs（测试里换成假的）。
var ensure := Callable()
## () -> Dictionary，同 Packs.refresh_manifest；不设就用 Packs。
var refresh := Callable()
## () -> int，同 Packs.content_version（用着的清单的内容版本）；不设就用 Packs。
var version := Callable()
## 本进程第一次要下包前先取一次新清单（启动时不联网，C-425；缓存的清单可能是旧的，C-427#8）。
var _refreshed := false

func is_available(meta) -> bool:
	return meta.pack == "builtin" or ResourceLoader.exists(meta.res_path)

## Mount `pack`: {ok: true} or {ok: false, code, error}. A pack the cached manifest does not list gets a fresh
## manifest first; a failed refresh still tries the pack (it may already be on disk).
func fetch(pack: String) -> Dictionary:
	if not _refreshed:
		_refreshed = true
		await _refresh()
	var result: Dictionary = await _ensure(pack)
	if str(result.get("code", "")) == "UNKNOWN_PACK":
		await _refresh()
		result = await _ensure(pack)
	return result

## The content version of the manifest in use (0 without one or without the pack service): a pack mounted without a
## part's file is asked for again only once this changes (SEN-C-430#7).
func manifest_version() -> int:
	if version.is_valid(): return int(version.call())
	var packs := _packs()
	return int(packs.get("content_version")) if packs != null and packs.get("content_version") != null else 0

func _ensure(pack: String) -> Dictionary:
	if ensure.is_valid(): return await ensure.call(pack)
	var packs := _packs()
	if packs == null: return {"ok": false, "code": "DISABLED", "error": "no Packs autoload"}
	return await packs.ensure_pack(pack)

func _refresh() -> Dictionary:
	if refresh.is_valid(): return await refresh.call()
	var packs := _packs()
	if packs == null: return {"ok": false, "code": "DISABLED", "error": "no Packs autoload"}
	return await packs.refresh_manifest()

static func _packs() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	return tree.root.get_node_or_null("Packs") if tree != null else null
