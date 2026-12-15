extends Node3D
## Presentation-only wrapper: connects child signals before tree entry and owns routing/errors.
signal preview_ready(summary:Dictionary)
signal preview_error(message:String)
signal closed(return_context:Dictionary)
## The parcel's scene is no longer loading on the loader's threads (_view_scene).
signal _view_scene_loaded
const VIEW_SCENE:="res://scenes/dynamic_farm/dynamic_farm.tscn"
const Contract:=preload("res://modules/dynamic_farm/map/geo_contract.gd")
const LoadingLayer:=preload("res://modules/ui/loading_overlay.gd")
const Warmup:=preload("res://modules/dynamic_farm/farm_warmup.gd")
const LayoutJob:=preload("res://modules/dynamic_farm/farm_layout_job.gd")
const STAGED_BUILD:="staged_build" # dynamic_farm.gd's STAGED_BUILD (its script is not loaded here before the scene)
const SLOW_FRAMES:="slow_frames" # dynamic_farm.gd's SLOW_FRAMES: frames_slow, for the parcel's build
const PHONE_SAVE:="phone_save" # phone_key.gd's ARG: the visitor's own save for the phone button (SEN-C-598)
var view_factory:=Callable() # isolated lifecycle fixture; production loads the fixed scene above
var _args:Dictionary={}
var _view:Node3D
var _epoch:=0
var _leaving:=false
var _state:="loading"
var _hud:CanvasLayer
var _panel:PanelContainer
var _message:Label
var _retry:Button
## C-289: the loading layer (AppRouter's, in English on the same backdrop, so the hand-over does not show) from the
## moment the host opens until the parcel is up (its save read too, `loading()`), moving all the while; else null.
var _loading:CanvasLayer
var _backdrop:=Color.TRANSPARENT
## The parcel's scene once loaded (kept for Retry), and whether its threaded load is under way (_view_scene).
var _packed:PackedScene
var _view_requested:=false
## C-300: the parcel's scene waits to be asked for until the layout's scripts are in (farm_layout_job.warm, V-1294).
var _view_after_warm:=false
## C-289 (W-1001): the loading layer's frames while it shows: when it came up (µs), the last frame, and the gaps between
## frames over LOAD_GAP_MS as [start µs, ms, ms of it drawing]; printed with the parcel's stages once it goes
## (PARCEL_LOAD).
const LOAD_GAP_MS:=150
var _load_started_us:=0
var _last_frame_us:=0
var _load_gaps:Array=[]
## The last frame's draw (RenderingServer.frame_pre_draw to frame_post_draw): its start (µs) and ms.
var _draw_started_us:=0
var _draw_ms:=0
## C-304: the parcel is up but its save still has not come (slow network): after this long the loading layer offers a
## way back to the map (Back to map, the host's own panel's words). Not shown at a normal speed: the save is asked for
## while the scene builds (prefetch_enter) and is usually there by the time it is up. Default BACK_AFTER_MS; the
## project setting BACK_AFTER_SETTING changes it without a build of the scene.
const BACK_AFTER_MS:=5000
const BACK_AFTER_SETTING:="sensen/dynamic_farm/load_back_after_ms"
const BACK_TO_MAP:="Back to map"
var back_after_ms:=int(ProjectSettings.get_setting(BACK_AFTER_SETTING,BACK_AFTER_MS))
## When (msec) the parcel came up still reading its save under the layer; -1 when not waiting so.
var _save_wait_started_ms:=-1
## C-301 (V-1291): the loading layer's frames are slow when the middle one of its last FRAME_SAMPLES (at least
## SLOW_AFTER_FRAMES of them) takes slow_frame_ms or more: a software renderer's (0.2–0.6 s a frame on an emulator), where
## each frame drawn costs more than it shows and takes the CPU from the load. Then the parcel is built without waiting
## for frames (dynamic_farm SLOW_FRAMES), as before C-289. A phone draws the layer in 16–33 ms. 0 turns it off; the
## project setting SLOW_FRAME_SETTING changes it without a build of the scene.
const SLOW_FRAME_MS:=100
const SLOW_FRAME_SETTING:="sensen/dynamic_farm/slow_frame_ms"
const FRAME_SAMPLES:=30
const SLOW_AFTER_FRAMES:=5
var slow_frame_ms:=int(ProjectSettings.get_setting(SLOW_FRAME_SETTING,SLOW_FRAME_MS))
var _frame_ms:=PackedInt32Array()
## C-301 (V-1291, C-301#85): a software renderer's frames are slow from the first, by its name (the GL_RENDERER,
## RenderingServer.get_video_adapter_name, holding one of SOFTWARE_RENDERERS, case aside). Its frames alone do not tell
## in time: on a SwiftShader emulator the layer draws in 33 ms while the scene is read on threads, and only the staged
## build's few frames take 0.5–0.6 s, too few to move the middle of the last ones. The project setting
## SOFTWARE_RENDERER_SETTING changes the names (empty: the frames alone tell) without a build of the scene.
## C-301#140: only under Compatibility (gl_compatibility). A software Vulkan (lavapipe, llvmpipe on an emulator's
## default renderer) built on the main thread stalled the layer 3.05–3.16 s on every opening, the staged build at most
## 0.8 s; there the frames alone tell.
const SOFTWARE_RENDERERS:=["SwiftShader","llvmpipe","softpipe"]
const SOFTWARE_RENDERER_SETTING:="sensen/dynamic_farm/software_renderers"
const NAMED_SLOW_METHOD:="gl_compatibility"
var rendering_method:=RenderingServer.get_current_rendering_method()
var software_renderer:=slow_by_name(rendering_method,RenderingServer.get_video_adapter_name(),
	ProjectSettings.get_setting(SOFTWARE_RENDERER_SETTING,SOFTWARE_RENDERERS))

func setup(args:Dictionary) -> void:
	_args={}
	# PHONE_SAVE: SEN-C-598's phone button on a visit (phone_key.gd ARG).
	for key in ["farm","dataset","block_id","preview_only","own_parcel","farm_store","visit",PHONE_SAVE]:
		if args.has(key):_args[key]=args[key].duplicate(true) if args[key] is Dictionary or args[key] is Array else args[key]
	_args["return_context"]=args.return_context.duplicate(true) if args.get("return_context") is Dictionary else {}
	if args.get(LoadingLayer.BACKDROP) is Color:_backdrop=args[LoadingLayer.BACKDROP]
func _ready() -> void:
	get_viewport().transparent_bg=false
	Warmup.start() # C-352: usually started on the map already
	_lay_out_ahead()
	_request_view()
	_build_hud()
	_show_loading(true) # Loading while the surface settles: Retry only after an error.
	if await _surface_settled():_open_view()

## C-168: as this scene is pushed the map asks Android for an opaque Godot surface (dynamic_farm_map._suspend_map), and
## Android replaces the surface on its UI thread. The parcel is built in one long frame (seconds under an emulator's
## software renderer); replaced during it, the render thread presents to the old surface (EGL_BAD_SURFACE) and Godot
## draws nothing more until the app is backgrounded. So the first build waits until the map plugin reports the surface
## opaque (at most SURFACE_WAIT_MS), then SURFACE_SETTLE_FRAMES drawn frames: the render thread is on the new surface.
## Without the plugin (desktop, tests) it builds at once. False when Back left meanwhile.
const MAP_PLUGIN:="GodotMap"
const RGBX_8888:=2 # android.graphics.PixelFormat: the map plugin's opaque format
const SURFACE_WAIT_MS:=1500
const SURFACE_SETTLE_FRAMES:=2
## Frames waited for the surface on the last open (tests).
var surface_wait_frames:=0
func _surface_settled() -> bool:
	surface_wait_frames=0
	if not Engine.has_singleton(MAP_PLUGIN):return true
	var plugin:=Engine.get_singleton(MAP_PLUGIN)
	if not is_instance_valid(plugin) or not _plugin_has(plugin,"getMapVisibilityState"):return true
	var started:=Time.get_ticks_msec()
	# getMapVisibilityState returns the UI thread's last snapshot and asks for a new one: a stale one is not opaque yet.
	while Time.get_ticks_msec()-started<SURFACE_WAIT_MS and not surface_is_opaque(str(plugin.getMapVisibilityState())):
		if not await _drawn_frame():return false
	for frame in SURFACE_SETTLE_FRAMES:
		if not await _drawn_frame():return false
	return true

## Android singletons are JavaObject wrappers: Object.has_method sees only the wrapper (MapBridgeAndroid._supports).
static func _plugin_has(plugin:Object,method:String) -> bool:
	if plugin.has_method("has_java_method"):return plugin.has_java_method(method)
	return plugin.has_method(method)

## One frame drawn (AppRouter._render_frame); false when Back left meanwhile.
func _drawn_frame() -> bool:
	await get_tree().process_frame
	if DisplayServer.get_name()!="headless":await RenderingServer.frame_post_draw
	surface_wait_frames+=1
	return not _leaving and is_inside_tree()

## The plugin's cached state (getMapVisibilityState): the opaque mode asked for, and the surface Android has made in it.
static func surface_is_opaque(state_json:String) -> bool:
	var state=JSON.parse_string(state_json)
	if not state is Dictionary or not state.has("godot_surface_mode"):return true # an older plugin: nothing to wait for
	return int(state.godot_surface_mode)&1==1 and int(state.get("godot_requested_format",0))==RGBX_8888 \
		and int(state.get("godot_observed_format",0))==RGBX_8888
func _build_hud() -> void:
	_hud=CanvasLayer.new();_hud.layer=30;add_child(_hud)
	var root:=Control.new();root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);root.mouse_filter=Control.MOUSE_FILTER_IGNORE;_hud.add_child(root)
	_panel=PanelContainer.new();_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE);_panel.offset_left=16;_panel.offset_top=32;_panel.offset_right=-16;root.add_child(_panel)
	var style:=StyleBoxFlat.new();style.bg_color=Color("FBF8F1");style.set_corner_radius_all(12);style.set_content_margin_all(12);_panel.add_theme_stylebox_override("panel",style)
	var column:=VBoxContainer.new();column.add_theme_constant_override("separation",10);_panel.add_child(column)
	_message=Label.new();_message.text="Loading dynamic farm…";_message.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART;_message.add_theme_color_override("font_color",Color("263E31"));column.add_child(_message)
	var actions:=HBoxContainer.new();column.add_child(actions)
	_retry=Button.new();_retry.text="Retry";_retry.custom_minimum_size.y=44;_retry.pressed.connect(_open_view);actions.add_child(_retry)
	var back:=Button.new();back.text="Back to map";back.custom_minimum_size.y=44;back.size_flags_horizontal=Control.SIZE_EXPAND_FILL;back.pressed.connect(_leave);actions.add_child(back)

func _valid_context() -> bool:
	var farm=_args.get("farm")
	# own_parcel: the owner's claimed parcel, farmed through ParcelFarming (C-34); visit: another player's, visited
	# (C-391, read only, its view's parcel this one); otherwise a read-only preview.
	return (_args.get("preview_only")==true or _args.get("own_parcel")==true or _visit_matches()) and Contract.valid_dataset(_args.get("dataset")) and farm is Dictionary and farm.get("schema")==4 and farm.get("dataset_version")==_args.dataset and farm.get("selection_unit")=="parcel" and _args.get("block_id") is String and _args.block_id.begins_with("p-") and _args.block_id.length()>2 and _args.block_id==farm.get("block_id")
## C-391: the visit's view is of the parcel being opened.
func _visit_matches() -> bool:
	var v=_args.get("visit")
	return v is Dictionary and v.get("parcel") is Dictionary and str(v.parcel.get("parcel_id",""))==str(_args.get("block_id",""))
func _open_view() -> void:
	if _leaving:return
	_epoch+=1;var epoch:=_epoch
	_drop_view()
	_state="loading";_show_loading(true)
	if not _valid_context():_failed("This dynamic farm preview is not available.",epoch);return
	var candidate:Node
	if view_factory.is_valid():candidate=view_factory.call()
	elif ResourceLoader.exists(VIEW_SCENE):
		var packed:=await _view_scene()
		if epoch!=_epoch or _leaving:return
		# C-352: the shaders its layout uses made first (a few frames, the loading layer up), their compile under way.
		# C-401: and the system's font list read (Localization.cjk_warming): the parcel's controls lay Chinese out in
		# UiKit's Nunito as they are built, reading that list on this thread otherwise, beside the warm-up's read.
		# SEN-C-856: only what the parcel opens with (Warmup.parcel_pending, not the figures' shaders), and while it opens
		# (until ready, an error or leaving) the warm-up neither reads its yards nor makes the figures' (Warmup.opening).
		Warmup.opening=true
		while Warmup.parcel_pending() or _cjk_warming():
			await get_tree().process_frame
			if epoch!=_epoch or _leaving:
				Warmup.opening=false
				return
		if packed!=null:candidate=packed.instantiate()
	if not candidate is Node3D or not candidate.has_method("setup"):
		if is_instance_valid(candidate):candidate.free()
		_failed("This build is missing the dynamic farm scene.",epoch);return
	for signal_name in ["preview_ready","preview_error","back_requested"]:
		if not candidate.has_signal(signal_name):
			candidate.free();_failed("This dynamic farm scene is not supported.",epoch);return
	_view=candidate
	# Connecting before add_child is essential: a valid child may report ready/error inside _ready.
	_view.preview_ready.connect(_ready_result.bind(epoch))
	_view.preview_error.connect(_failed.bind(epoch))
	_view.back_requested.connect(_child_back.bind(epoch))
	var view_args:=_args.duplicate(true)
	view_args[STAGED_BUILD]=true # C-289: laid out on a worker thread, the loading layer moving meanwhile
	view_args[SLOW_FRAMES]=frames_slow
	_view.setup(view_args)
	if _leaving or _state=="error":_drop_view();return
	add_child(_view)
static func _cjk_warming() -> bool:
	var l10n:=(Engine.get_main_loop() as SceneTree).root.get_node_or_null(^"Localization")
	return l10n!=null and l10n.has_method(&"cjk_warming") and l10n.cjk_warming()
func _ready_result(summary:Dictionary,epoch:int) -> void:
	if epoch!=_epoch or _leaving or _state!="loading":return
	if summary.get("dataset")!=_args.dataset or summary.get("block_id")!=_args.block_id:
		_failed("This preview does not match the selected parcel.",epoch);return
	_state="ready";_panel.hide();Warmup.opening=false;preview_ready.emit(summary.duplicate(true))
	if not _view_loading():_show_loading(false)
	elif _loading!=null:_save_wait_started_ms=Time.get_ticks_msec()
func _failed(message:String,epoch:int) -> void:
	if epoch!=_epoch or _leaving:return
	_state="error";Warmup.opening=false
	_show_loading(false)
	if is_instance_valid(_view):
		_view.process_mode=Node.PROCESS_MODE_DISABLED
		if _view.is_inside_tree() and _view.has_method("suspend"):_view.suspend()
	_panel.show();_retry.show();_message.text=message if not message.is_empty() else "Could not open this farm. Please try again."
	preview_error.emit(_message.text)
func _child_back(epoch:int) -> void:
	if epoch==_epoch:_leave()
func _leave() -> void:
	if _leaving:return
	_leaving=true;_epoch+=1
	_finish_leave.call_deferred()
func _finish_leave() -> void:
	if not is_inside_tree():return
	var router:=get_node_or_null("/root/AppRouter")
	if router and router.has_method("top_instance") and router.top_instance()==self:
		router.pop_instance()
	else:closed.emit(_args.get("return_context",{}).duplicate(true))
func is_back_navigation_locked() -> bool:
	# Android Back closes the farm's open drawer (the bag, C-74) before it leaves the farm.
	if is_instance_valid(_view) and _view.has_method("close_modal") and _view.close_modal():return true
	_leave();return true
func suspend() -> void:
	process_mode=Node.PROCESS_MODE_DISABLED
	if is_instance_valid(_hud):_hud.hide()
	if _loading!=null:_loading.hide();_loading.set_process_input(false) # it takes every touch while it shows
	if is_instance_valid(_view) and _view.has_method("suspend"):_view.suspend()
func resume() -> void:
	process_mode=Node.PROCESS_MODE_INHERIT
	get_viewport().transparent_bg=false
	if is_instance_valid(_hud):_hud.show()
	if _loading!=null:_loading.show();_loading.set_process_input(true)
	# C-289: one still being laid out resumes too, or its layout would never be taken.
	if is_instance_valid(_view) and _state!="error" and _view.has_method("resume"):_view.resume()
func _drop_view() -> void:
	if not is_instance_valid(_view):return
	if _view.is_inside_tree() and _view.has_method("suspend"):_view.suspend()
	if _view.get_parent()==self:remove_child(_view)
	_view.queue_free();_view=null
func presentation_state() -> Dictionary:
	var result:={"state":_state,"viewport_transparent":get_viewport().transparent_bg}
	if is_instance_valid(_view):
		for child in _view.get_children():
			if child is WorldEnvironment and child.environment != null:
				result["environment_mode"]=child.environment.background_mode
				result["background_rgba"]=child.environment.background_color.to_html(true)
	return result
func _exit_tree() -> void:
	_leaving=true;_epoch+=1;_view_after_warm=false;Warmup.opening=false
	# C-300: a layout started for the parcel and never taken (Back before its scene was up) is freed once done.
	if _args.get("farm") is Dictionary:LayoutJob.drop(_args.farm)
	LayoutJob.release()
	if _loading!=null:_report_load() # C-304: left while loading (Back to map, system Back): state "left"
	# A load still on the loader's threads is taken by AppRouter once done (C-125), never waited for here.
	if _view_requested:
		_view_requested=false
		var router:=get_node_or_null("/root/AppRouter")
		if router!=null and router.has_method("adopt_threaded_load"):router.adopt_threaded_load(VIEW_SCENE)

## C-289: the parcel's scene loads on the loader's threads from the moment the host opens (about 1.8 s on a desktop,
## a frozen frame when loaded here on the main thread), while the surface settles and the loading layer moves.
## Not with a view_factory. Under the Compatibility renderer too, where AppRouter loads on the main thread (C-301:
## AppRouter.sync_loads).
func _request_view() -> void:
	if _leaving or view_factory.is_valid() or _packed!=null or _view_requested or not _valid_context() or not ResourceLoader.exists(VIEW_SCENE):return
	_view_after_warm=LayoutJob.warming() # never loaded alongside the layout's scripts: asked for once they are in
	if _view_after_warm:return
	_view_requested=ResourceLoader.load_threaded_request(VIEW_SCENE,"PackedScene")==OK

## The layout's scripts in, the parcel's scene asked for (C-300). Not once the host has left (C-375): out of the tree,
## not yet freed, its request would never be taken (_exit_tree hands over only one already made).
func _request_after_warm() -> void:
	if _view_after_warm and not _leaving and not LayoutJob.warming():
		_view_after_warm=false;_request_view()

## C-300: the parcel's layout is asked for now, unless the map did as the parcel's data came in (farm_layout_job.gd);
## it starts on a worker thread once its script is at hand, and the parcel takes it once its scene is up. Not with a
## view_factory, nor under the Compatibility renderer (LayoutJob.available; C-301: there the parcel starts its layout
## on a worker thread once its scene is up).
func _lay_out_ahead() -> void:
	if view_factory.is_valid() or not _valid_context():return
	LayoutJob.start(_args.farm)

## The parcel's scene: the threaded load once done (_process watches it frame by frame), else loaded here. C-301: never
## taken still loading (load_threaded_get waiting on the main thread): under Compatibility the load then waits for the
## main thread's next frame, and neither goes on (a Huawei MRR-W39 frozen, 0% CPU).
func _view_scene() -> PackedScene:
	_request_view()
	while _view_after_warm and not _leaving:
		await get_tree().process_frame
		_request_after_warm()
	if _leaving:return null
	if _view_requested and ResourceLoader.load_threaded_get_status(VIEW_SCENE)==ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await _view_scene_loaded
	if _view_requested:
		_view_requested=false
		_packed=ResourceLoader.load_threaded_get(VIEW_SCENE) as PackedScene # a failed load is taken too
	if _packed==null:_packed=load(VIEW_SCENE) as PackedScene
	return _packed

## C-301 (V-1291): the loading layer's frames are slow (SLOW_FRAME_MS), a software renderer's always (slow_frame_ms 0
## turns both off).
func frames_slow() -> bool:
	if slow_frame_ms<=0:return false
	if software_renderer:return true
	if _frame_ms.size()<SLOW_AFTER_FRAMES:return false
	return _middle_frame_ms()>=slow_frame_ms

## C-301#140: under Compatibility (`method`), `adapter` is a software renderer by `names`.
static func slow_by_name(method:String,adapter:String,names) -> bool:
	return method==NAMED_SLOW_METHOD and is_software_renderer(adapter,names)

## C-301: `adapter` (a GL_RENDERER) holds one of `names`, case aside.
static func is_software_renderer(adapter:String,names) -> bool:
	for name in names:
		if not str(name).is_empty() and adapter.containsn(str(name)):return true
	return false

## The middle of the loading layer's last frames (ms), 0 before any.
func _middle_frame_ms() -> int:
	if _frame_ms.is_empty():return 0
	var sorted:=_frame_ms.duplicate();sorted.sort()
	return sorted[sorted.size()/2]

## Shows or takes away the loading layer; while it shows, the layer takes every touch and the host's panel is hidden.
func _show_loading(on:bool) -> void:
	set_process(on)
	if not on:
		if _loading!=null:
			remove_child(_loading);_loading.queue_free();_loading=null
			RenderingServer.frame_pre_draw.disconnect(_on_pre_draw);RenderingServer.frame_post_draw.disconnect(_on_post_draw)
			_report_load()
		return
	_panel.hide();_retry.hide()
	if _loading!=null:return
	_save_wait_started_ms=-1
	_load_started_us=Time.get_ticks_usec();_last_frame_us=_load_started_us;_load_gaps=[];_draw_ms=0;_frame_ms.clear()
	RenderingServer.frame_pre_draw.connect(_on_pre_draw);RenderingServer.frame_post_draw.connect(_on_post_draw)
	_loading=LoadingLayer.new()
	_loading.english=true
	_loading.backdrop=_backdrop
	add_child(_loading)

## The parcel is still loading after it is ready: its save is read (dynamic_farm.loading()).
func _view_loading() -> bool:
	return is_instance_valid(_view) and _view.has_method("loading") and bool(_view.call("loading"))

func _on_pre_draw() -> void:_draw_started_us=Time.get_ticks_usec()
func _on_post_draw() -> void:_draw_ms=int((Time.get_ticks_usec()-_draw_started_us)/1000)

## One line per opening, the stages and the frames the loading layer could not draw (logcat: the godot tag, at the
## error level, the one some phones keep, W-1001 V-1113). C-301: also the middle frame (ms), whether the frames were
## slow, whether the renderer is a software one taken slow by its name and the rendering method.
func _report_load() -> void:
	var now:=Time.get_ticks_usec()
	var ms:=func(us:int) -> int:return int((us-_load_started_us)/1000)
	var stages:=[]
	if is_instance_valid(_view) and _view.get("load_marks") is Array:
		for mark:Array in _view.load_marks:stages.append([mark[0],ms.call(mark[1]),mark[2]])
	var gaps:=_load_gaps.map(func(gap:Array):return [ms.call(gap[0]),gap[1],gap[2]])
	printerr("PARCEL_LOAD ",JSON.stringify({"state":"left" if _leaving else _state,"ms":ms.call(now),"stages":stages,"stalls":gaps,
		"frame_ms":_middle_frame_ms(),"slow_frames":frames_slow(),"software_renderer":software_renderer,"rendering_method":rendering_method}))

func _process(_delta:float) -> void:
	if _loading!=null:
		var now:=Time.get_ticks_usec()
		if now-_last_frame_us>LOAD_GAP_MS*1000:_load_gaps.append([_last_frame_us,int((now-_last_frame_us)/1000),_draw_ms])
		_frame_ms.append(int((now-_last_frame_us)/1000))
		if _frame_ms.size()>FRAME_SAMPLES:_frame_ms.remove_at(0)
		_last_frame_us=now
	_request_after_warm()
	if _view_requested and ResourceLoader.load_threaded_get_status(VIEW_SCENE)!=ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		_view_scene_loaded.emit()
	if _state=="ready" and not _view_loading():_show_loading(false)
	elif _loading!=null and _save_wait_started_ms>=0 and not _loading.close_button.visible \
			and Time.get_ticks_msec()-_save_wait_started_ms>=back_after_ms:
		_offer_back()

## C-304: the save is slow: Back to map shows on the moving layer and leaves as the panel's Back does (the parcel goes
## with the host; its save, if it comes later, is dropped with it).
func _offer_back() -> void:
	_loading.offer_back(BACK_TO_MAP)
	_loading.close_button.pressed.connect(_leave)
	printerr("PARCEL_LOAD_BACK ",JSON.stringify({"save_wait_ms":Time.get_ticks_msec()-_save_wait_started_ms}))
