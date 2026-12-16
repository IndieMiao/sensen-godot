extends GdUnitTestSuite
## 场景栈：push 挂到 root 并 suspend 前一层；pop 释放顶层并 resume 新顶层；返回键先 pop。

const PROBE := "res://tests/fixtures/scenes/stack_probe.tscn"

func test_loading_navigation_blocks_duplicate_requests_and_back_until_ready() -> void:
	AppRouter.open_instance(PROBE, {"loading": true})
	assert_bool(AppRouter._navigation_pending).is_true()
	assert_bool(AppRouter._loading.visible).is_true()
	AppRouter.open_instance(PROBE)
	AppRouter.handle_back()
	while AppRouter._navigation_pending: await get_tree().process_frame
	assert_int(AppRouter.instance_depth()).is_equal(1)
	assert_that(AppRouter.top_instance().args).is_equal({"loading": true})
	assert_that(AppRouter._loading).is_null()

## C-401: a place is made only once Localization's Chinese warm-up has read the system's font list (Godot's Android OS
## reads it with no lock of its own, and a place's controls may read it laying Chinese out): loaded meanwhile, it waits
## under its loading layer, frames going on, and is pushed once the warm-up is done.
func test_a_place_waits_for_the_font_list_read() -> void:
	while Localization.cjk_warming(): await get_tree().process_frame   # a start-up warm-up still running
	var keep := Localization._cjk_warm
	var hold := Semaphore.new()
	Localization._cjk_warm = WorkerThreadPool.add_task(hold.wait)   # the warm-up, its read under way
	AppRouter.open_instance(PROBE, {"k": 2})
	for frame in 30: await get_tree().process_frame
	var depth := AppRouter.instance_depth()
	var loading_shown: bool = AppRouter._loading != null and AppRouter._loading.visible
	hold.post()
	while AppRouter._navigation_pending: await get_tree().process_frame
	assert_int(depth).is_equal(0)
	assert_bool(loading_shown).is_true()
	assert_int(AppRouter.instance_depth()).is_equal(1)
	assert_that(AppRouter.top_instance().args).is_equal({"k": 2})
	assert_int(Localization._cjk_warm).is_equal(-2)
	Localization._cjk_warm = keep

## SEN-C-878: a hold (the dynamic farm map's: the profile's script still on its loader thread, V-1294) keeps the scene's
## load from starting; the loading layer is up from the call on, frames going on; the scene loads and is pushed once the
## hold lets go.
func test_a_hold_keeps_the_load_back_under_the_loading_layer() -> void:
	var held := [true]
	AppRouter.open_instance(PROBE, {"k": 3}, func() -> bool: return held[0])
	var layer_at_once: bool = AppRouter._loading != null and AppRouter._loading.is_inside_tree() and AppRouter._loading.visible
	for frame in 30: await get_tree().process_frame
	var status := ResourceLoader.load_threaded_get_status(PROBE)
	var depth := AppRouter.instance_depth()
	var layer_held: bool = AppRouter._loading != null and AppRouter._loading.is_inside_tree() and AppRouter._loading.visible
	held[0] = false
	while AppRouter._navigation_pending: await get_tree().process_frame
	assert_bool(layer_at_once).is_true()
	assert_int(status).is_equal(ResourceLoader.THREAD_LOAD_INVALID_RESOURCE)   # not asked for while held
	assert_int(depth).is_equal(0)
	assert_bool(layer_held).is_true()
	assert_int(AppRouter.instance_depth()).is_equal(1)
	assert_that(AppRouter.top_instance().args).is_equal({"k": 3})

## SEN-C-880: a hold that never lets go (the profile's script's load never ending) keeps the load back hold_limit_ms at
## most: then the place counts as not opening, the layer's close key shows, and the load was never asked for.
func test_a_hold_that_never_lets_go_gives_up_at_its_limit() -> void:
	var limit_was: int = AppRouter.hold_limit_ms
	AppRouter.hold_limit_ms = 300
	var started := Time.get_ticks_msec()
	AppRouter.open_instance(PROBE, {"k": 4}, func() -> bool: return true)
	while AppRouter._navigation_pending and not AppRouter._loading.close_button.visible and Time.get_ticks_msec() - started < 5000:
		await get_tree().process_frame
	var waited := Time.get_ticks_msec() - started
	var close_shown: bool = AppRouter._loading != null and AppRouter._loading.close_button.visible
	var status := ResourceLoader.load_threaded_get_status(PROBE)
	var depth := AppRouter.instance_depth()
	AppRouter.hold_limit_ms = limit_was
	if close_shown: AppRouter._loading.close_button.pressed.emit()
	await get_tree().process_frame
	assert_bool(close_shown).is_true()
	assert_int(waited).is_between(300, 2000)
	assert_int(status).is_equal(ResourceLoader.THREAD_LOAD_INVALID_RESOURCE)   # never asked for
	assert_int(depth).is_equal(0)
	assert_bool(AppRouter._navigation_pending).is_false()

## 李元芳 on 0.3.0 (11-06): a scene whose threaded load failed once failed again at once on every later try, until the
## app restarted — the failed load was never taken from ResourceLoader. Now it is: a place that failed opens on the next
## try once it can (here: the file fixed in between).
func test_a_failed_load_does_not_lock_the_place_out() -> void:
	var path := OS.get_user_data_dir().path_join("router_flaky_probe.tscn")
	var broken := '[gd_scene format=3]\n\n[node name="X" type="Node"]\nscript = ExtResource("nope")\n'
	FileAccess.open(path, FileAccess.WRITE).store_string(broken)
	assert_object(await AppRouter._load_with_feedback(path)).is_null()   # fails twice (both tries), then the card
	AppRouter._clear_transition()
	await get_tree().process_frame   # the overlay freed
	FileAccess.open(path, FileAccess.WRITE).store_string('[gd_scene format=3]\n\n[node name="X" type="Node"]\n')
	var packed: PackedScene = await AppRouter._load_with_feedback(path)
	assert_object(packed).is_not_null()   # before: the stale failed load answered at once
	AppRouter._clear_transition()
	await get_tree().process_frame
	DirAccess.remove_absolute(path)

## 周瑜 on #805: a try left at the time limit keeps its request on the load; if that load then fails, the next try's
## take must clear both requests, or the place is locked out again.
func test_a_failed_load_left_over_from_a_timeout_is_cleared_too() -> void:
	var path := OS.get_user_data_dir().path_join("router_flaky_probe2.tscn")
	FileAccess.open(path, FileAccess.WRITE).store_string('[gd_scene format=3]\n\n[node name="X" type="Node"]\nscript = ExtResource("nope")\n')
	ResourceLoader.load_threaded_request(path, "PackedScene")   # the timed-out try's request, never taken
	while ResourceLoader.load_threaded_get_status(path) == ResourceLoader.THREAD_LOAD_IN_PROGRESS: await get_tree().process_frame
	assert_object(await AppRouter._load_with_feedback(path)).is_null()
	AppRouter._clear_transition()
	await get_tree().process_frame
	FileAccess.open(path, FileAccess.WRITE).store_string('[gd_scene format=3]\n\n[node name="X" type="Node"]\n')
	assert_object(await AppRouter._load_with_feedback(path)).is_not_null()
	AppRouter._clear_transition()
	await get_tree().process_frame
	DirAccess.remove_absolute(path)

## 0.3.3 h1 (李元芳 on gs66, 11-09): under the Compatibility renderer the threaded loads never finished; there the
## router loads on the main thread — no threaded request left behind — and a scene that cannot load still gives the card.
func test_sync_loads_open_without_a_threaded_request_and_still_fail_with_the_card() -> void:
	var keep := AppRouter.sync_loads
	AppRouter.sync_loads = true
	var path := OS.get_user_data_dir().path_join("router_sync_probe.tscn")
	FileAccess.open(path, FileAccess.WRITE).store_string('[gd_scene format=3]\n\n[node name="X" type="Node"]\n')
	assert_object(await AppRouter._load_with_feedback(path)).is_not_null()
	assert_int(ResourceLoader.load_threaded_get_status(path)).is_equal(ResourceLoader.THREAD_LOAD_INVALID_RESOURCE)
	AppRouter._clear_transition()
	await get_tree().process_frame
	assert_object(await AppRouter._load_with_feedback(path.get_basename() + "_missing.tscn")).is_null()
	assert_bool(AppRouter._loading.close_button.visible).is_true()   # the card's way out
	AppRouter._clear_transition()
	for i in 3: await get_tree().process_frame   # the card and its overlay freed
	AppRouter.sync_loads = keep
	DirAccess.remove_absolute(path)

## C-125: a threaded load whose requester went away is taken once done, without the main thread waiting for it.
func test_an_adopted_threaded_load_is_taken_once_done() -> void:
	var path := OS.get_user_data_dir().path_join("router_adopted_probe.tscn")
	FileAccess.open(path, FileAccess.WRITE).store_string('[gd_scene format=3]\n\n[node name="X" type="Node"]\n')
	ResourceLoader.load_threaded_request(path, "PackedScene")
	AppRouter.adopt_threaded_load(path)
	assert_bool(AppRouter.is_processing()).is_true()
	for i in 600:
		if AppRouter._orphan_loads.is_empty(): break
		await get_tree().process_frame
	assert_array(AppRouter._orphan_loads).is_empty()
	assert_int(ResourceLoader.load_threaded_get_status(path)).is_equal(ResourceLoader.THREAD_LOAD_INVALID_RESOURCE)
	assert_bool(AppRouter.is_processing()).is_false()
	DirAccess.remove_absolute(path)

func after_test() -> void:
	while AppRouter.instance_depth() > 0:
		AppRouter.pop_instance()
		await get_tree().process_frame

func test_push_passes_args_and_suspends_previous_top() -> void:
	var a := AppRouter.push_instance(PROBE, {"k": 1})
	assert_int(AppRouter.instance_depth()).is_equal(1)
	assert_that(a.args).is_equal({"k": 1})
	assert_bool(a.get_parent() == get_tree().root).is_true()
	var b := AppRouter.push_instance(PROBE)
	assert_int(AppRouter.instance_depth()).is_equal(2)
	assert_int(a.suspended).is_equal(1)
	assert_int(b.suspended).is_equal(0)
	assert_bool(AppRouter.top_instance() == b).is_true()

func test_pop_frees_top_and_resumes_previous() -> void:
	var a := AppRouter.push_instance(PROBE)
	var b := AppRouter.push_instance(PROBE)
	AppRouter.pop_instance()
	await get_tree().process_frame
	assert_bool(is_instance_valid(b)).is_false()
	assert_int(AppRouter.instance_depth()).is_equal(1)
	assert_int(a.resumed).is_equal(1)

func test_back_pops_when_stack_not_empty() -> void:
	var a := AppRouter.push_instance(PROBE)
	AppRouter.handle_back()
	await get_tree().process_frame
	assert_bool(is_instance_valid(a)).is_false()
	assert_int(AppRouter.instance_depth()).is_equal(0)

func test_back_respects_top_instance_lock() -> void:
	var a := AppRouter.push_instance(PROBE)
	a.back_locked = true
	AppRouter.handle_back()
	await get_tree().process_frame
	assert_bool(is_instance_valid(a)).is_true() # 锁住时不得弹栈
	assert_int(AppRouter.instance_depth()).is_equal(1)
	a.back_locked = false
	AppRouter.handle_back()
	await get_tree().process_frame
	assert_int(AppRouter.instance_depth()).is_equal(0)

## C1（2026-09-04 终审）：压栈场景必须真的接管视口的当前相机，光隐藏节点不够——
## Godot 4 里 Camera3D 只有 current==true 或是视口里第一台相机时才会被选中。
func test_push_makes_probe_camera_current_and_pop_restores_previous() -> void:
	var a := AppRouter.push_instance(PROBE)
	assert_bool(get_viewport().get_camera_3d() == a.cam).is_true()
	var b := AppRouter.push_instance(PROBE)
	assert_bool(get_viewport().get_camera_3d() == b.cam).is_true()
	AppRouter.pop_instance()
	await get_tree().process_frame
	assert_bool(get_viewport().get_camera_3d() == a.cam).is_true()

func test_back_action_table_includes_city_select() -> void:
	assert_int(AppRouter.back_action_for_scene(AppRouter.CITY_SELECT)).is_equal(AppRouter.BACK_LEAVE_APP)
	assert_str(AppRouter.qa_scene_path(PackedStringArray(["--qa-scene=city"]))).is_equal(AppRouter.CITY_SELECT)
	assert_str(AppRouter.qa_scene_path(PackedStringArray(["--qa-scene=farm"]))).is_equal(AppRouter.FARM)
