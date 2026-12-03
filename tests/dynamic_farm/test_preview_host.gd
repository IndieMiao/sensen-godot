extends SceneTree
const Host:=preload("res://scenes/dynamic_farm/dynamic_farm_host.tscn")
const RouterFixture:=preload("res://tests/dynamic_farm/app_router_fixture.gd")
const LoadingLayer:=preload("res://modules/ui/loading_overlay.gd")
class View extends Node3D:
	signal preview_ready(summary:Dictionary)
	signal preview_error(message:String)
	signal back_requested
	var args:Dictionary={}
	var fail:=false
	var paused:=false
	## C-289: still reading its save after it is up (dynamic_farm.loading()); only on a fixture that has it.
	var still_loading:=false
	func setup(value:Dictionary) -> void:args=value
	func _ready() -> void:
		if fail:preview_error.emit("Preview fixture failure.")
		else:preview_ready.emit({"dataset":args.dataset,"block_id":args.block_id})
	func suspend() -> void:paused=true
	func resume() -> void:paused=false
class Router extends Node:
	var top:Node
	var pops:=0
	func top_instance() -> Node:return top
	func pop_instance() -> void:
		pops+=1
		if is_instance_valid(top):top.suspend()
		top=null
## The Android map plugin's visibility state as the host reads it (GodotMapPlugin.getMapVisibilityState): transparent
## (the UI thread's snapshot from before the map asked for opaque) for `stale` calls, then opaque.
class SurfacePlugin extends Object:
	var stale:=0
	var calls:=0
	func getMapVisibilityState() -> String:
		calls+=1
		if calls<=stale:return JSON.stringify({"godot_surface_mode":2,"godot_requested_format":-3,"godot_observed_format":-3})
		return JSON.stringify({"godot_surface_mode":5,"godot_requested_format":2,"godot_observed_format":2})
## An Android singleton: a JavaObject wrapper whose has_method does not see the Java methods (MapBridgeAndroid._supports).
class JavaWrapper extends Object:
	func has_java_method(method:String) -> bool:return method=="getMapVisibilityStateJava"
	func getMapVisibilityState() -> String:return "{}"
var checked:=0
var failed:=0
var _fixture_fail:=false
func _initialize() -> void:_run.call_deferred()
func verify(value:bool,label:String) -> void:
	checked+=1
	if not value:failed+=1
	print("PASS " if value else "FAIL ",label)
func _factory() -> Node3D:
	var v:=View.new();v.fail=_fixture_fail;return v
## A View that also tells the host it is still loading after it is up (C-289).
class LoadingView extends View:
	func loading() -> bool:return still_loading
func _loading_factory() -> Node3D:
	var v:=LoadingView.new();v.still_loading=true;return v
func args() -> Dictionary:
	return {"dataset":"sf-dynamic-farm-20261118-r4","block_id":"p-A","preview_only":true,"farm":{"schema":4,"dataset_version":"sf-dynamic-farm-20261118-r4","selection_unit":"parcel","block_id":"p-A"},"return_context":{"zoom":18.5}}
## C-168: the parcel is built only once Android has made the opaque surface the map asked for, and its loading limit
## counts drawn frames only.
func _surface_checks(router:Node) -> void:
	var Host_:=preload("res://scenes/dynamic_farm/dynamic_farm_host.gd")
	verify(Host_.surface_is_opaque("{}"),"C-168: an older plugin without surface state is not waited for")
	verify(not Host_.surface_is_opaque(JSON.stringify({"godot_surface_mode":2,"godot_requested_format":-3,"godot_observed_format":-3})),
		"C-168: a snapshot from before the opaque request is not ready")
	verify(not Host_.surface_is_opaque(JSON.stringify({"godot_surface_mode":5,"godot_requested_format":2,"godot_observed_format":-2147483648})),
		"C-168: opaque asked for but no surface made in it yet is not ready")
	verify(Host_.surface_is_opaque(JSON.stringify({"godot_surface_mode":5,"godot_requested_format":2,"godot_observed_format":2})),
		"C-168: the opaque surface made is ready")
	var java:=JavaWrapper.new()
	verify(not Host_._plugin_has(java,"getMapVisibilityState") and Host_._plugin_has(java,"getMapVisibilityStateJava"),
		"C-168: an Android singleton's methods are asked through has_java_method, not the wrapper's has_method")
	java.free()
	var plugin:=SurfacePlugin.new();plugin.stale=2
	Engine.register_singleton("GodotMap",plugin)
	var host=Host.instantiate();host.view_factory=_factory;host.setup(args());router.top=host;root.add_child(host)
	verify(host._state=="loading" and not is_instance_valid(host._view),"C-168: no parcel is built while Android still has the old surface")
	verify(is_instance_valid(host._loading) and not host._panel.visible and not host._retry.visible,
		"C-168: waiting for the surface shows loading (C-289: the loading layer), without Retry")
	for frame in 8:
		if host._state!="loading":break
		await process_frame
	verify(host._state=="ready" and plugin.calls==3,"C-168: the parcel is built after the opaque surface is reported")
	verify(host.surface_wait_frames==2+host.SURFACE_SETTLE_FRAMES,"C-168: then two more frames on the new surface first")
	host.queue_free();await process_frame
	plugin.calls=0
	var left=Host.instantiate();left.view_factory=_factory;left.setup(args());router.top=left;root.add_child(left)
	left._leave();await process_frame;await process_frame;await process_frame;await process_frame
	verify(not is_instance_valid(left._view),"C-168: Back while waiting for the surface builds no parcel")
	if is_instance_valid(left):left.queue_free()
	await process_frame
	Engine.unregister_singleton("GodotMap");plugin.free()
	var farm:Node3D=load("res://scenes/dynamic_farm/dynamic_farm.gd").new()
	verify(not farm.loading_timed_out(19.0),"C-168: one long stalled frame (the build, a lost surface) is not a timeout")
	var spent:=false
	for frame in 59:spent=farm.loading_timed_out(1.0) or spent
	verify(not spent,"C-168: 60 drawn frames, capped at 0.25 s each, stay under the 15 s limit")
	verify(farm.loading_timed_out(1.0),"C-168: past 15 s of drawn frames the scene still gives up")
	farm.free()

## C-289: the host's loading layer: AppRouter's look (English, on the backdrop it was opened with) from the host's first
## frame until the parcel is up and its save read; it takes the touches meanwhile.
func _loading_checks(router:Node) -> void:
	var host=Host.instantiate();host.view_factory=_loading_factory
	var with_backdrop:=args();with_backdrop[LoadingLayer.BACKDROP]=Color("E7F0DF")
	host.setup(with_backdrop);router.top=host;root.add_child(host)
	var layer:CanvasLayer=host._loading
	verify(is_instance_valid(layer) and layer.english and layer.backdrop==Color("E7F0DF") and layer.layer==120,
		"C-289: the host's loading layer is AppRouter's, in English, on the colour it was opened with")
	verify(host._state=="ready" and host._loading==layer,"C-289: up but still reading its save: the loading layer stays")
	await process_frame
	verify(host._loading==layer and layer.progress.visible and layer.progress.indeterminate,"C-289: and keeps moving")
	host.suspend()
	verify(not layer.visible and not layer.is_processing_input() and host._view.paused,"C-289: under a scene pushed over it, the layer neither shows nor takes touches")
	host.resume()
	verify(layer.visible and layer.is_processing_input() and not host._view.paused,"C-289: back, it shows again and the loading parcel goes on")
	verify(not layer.close_button.visible and host.back_after_ms==host.BACK_AFTER_MS and host.BACK_AFTER_MS==5000,
		"C-304: no Back to map while the save has been read for under 5 s (the default)")
	host._view.still_loading=false
	await process_frame;await process_frame
	verify(host._loading==null and (not is_instance_valid(layer) or not layer.is_inside_tree()),"C-289: its save read, the layer goes")
	host._view.still_loading=true
	host._open_view() # Retry builds again: the layer is back until it is up
	verify(is_instance_valid(host._loading),"C-289: Retry shows the loading layer again")
	host.queue_free();await process_frame
	await _slow_save_checks(router)
	var plain=Host.instantiate();plain.view_factory=_loading_factory;plain.setup(args());router.top=plain;root.add_child(plain)
	verify(plain._loading.backdrop==Color.TRANSPARENT,"C-289: opened without a backdrop, it stands on the paper and map picture")
	plain.queue_free();await process_frame

## C-304: the parcel up, its save slow: after back_after_ms the moving layer offers Back to map, which alone takes touches
## and leaves (the parcel goes with the host); a save read in time never shows it.
func _slow_save_checks(router:Node) -> void:
	var host=Host.instantiate();host.view_factory=_loading_factory;host.setup(args());host.back_after_ms=150
	router.top=host;root.add_child(host)
	var layer:CanvasLayer=host._loading
	await process_frame
	verify(host._state=="ready" and not layer.close_button.visible,"C-304: just up, still reading its save: no Back to map yet")
	var started:=Time.get_ticks_msec()
	while not layer.close_button.visible and Time.get_ticks_msec()-started<3000:await process_frame
	var waited:=Time.get_ticks_msec()-started
	verify(layer.close_button.visible and waited>=100,"C-304: the save still not read after back_after_ms: Back to map shows (%d ms)"%waited)
	verify(layer.close_button.text=="Back to map" and layer.progress.visible and layer.progress.indeterminate
		and layer.message.text=="Loading...","C-304: on the same moving layer, its words unchanged, the button says Back to map")
	verify(layer.is_processing_input() and host._loading==layer and host._state=="ready","C-304: the layer stays, taking touches")
	layer.close_button.size=Vector2(120,44);layer.close_button.global_position=Vector2(100,300)
	var outside:=InputEventScreenTouch.new();outside.pressed=true;outside.position=Vector2(10,10)
	var inside:=InputEventScreenTouch.new();inside.pressed=true;inside.position=Vector2(150,320)
	var key:=InputEventKey.new();key.pressed=true;key.keycode=KEY_SPACE
	verify(layer.takes(outside) and layer.takes(key),"C-304: a touch beside the button, or a key, is still taken by the layer")
	verify(not layer.takes(inside),"C-304: a touch on the button is let through to it")
	var pops:int=router.pops
	layer.close_button.pressed.emit();layer.close_button.pressed.emit()
	await process_frame;await process_frame
	verify(router.pops==pops+1 and host._leaving,"C-304: Back to map leaves the farm, once")
	verify(not is_instance_valid(host) or not host.is_inside_tree() or host._leaving,"C-304: the host is going")
	if is_instance_valid(host):host.queue_free()
	await process_frame
	# A save read in time (here 1 frame after the parcel is up): no button.
	var quick=Host.instantiate();quick.view_factory=_loading_factory;quick.setup(args());quick.back_after_ms=150
	router.top=quick;root.add_child(quick)
	var quick_layer:CanvasLayer=quick._loading
	var saw_back:bool=quick_layer.close_button.visible
	quick._view.still_loading=false
	await process_frame;await process_frame
	verify(not saw_back and quick._loading==null,"C-304: a save read in time: the layer goes without ever offering Back to map")
	quick.queue_free();await process_frame
	# Retry after an error starts a new layer: its wait starts again.
	var again=Host.instantiate();again.view_factory=_loading_factory;again.setup(args())
	router.top=again;root.add_child(again)
	verify(again._save_wait_started_ms>=0,"C-304: the wait for the save starts as the parcel comes up")
	again._failed("boom",again._epoch)
	verify(again._loading==null,"C-304: an error takes the layer, with its button, away")
	again._open_view()
	verify(is_instance_valid(again._loading) and not again._loading.close_button.visible,"C-304: Retry's layer starts without the button")
	again.queue_free();await process_frame

## C-301 (V-1291): the loading layer's frames are slow by the middle of its last ones, never from a few alone nor from a
## phone's few long ones among many quick; the parcel is told through SLOW_FRAMES.
func _slow_frame_checks(router:Node) -> void:
	var host=Host.instantiate();host.view_factory=_factory;host.setup(args());router.top=host;root.add_child(host)
	verify(host.slow_frame_ms==100,"C-301: slow from 100 ms a frame")
	verify(not host.frames_slow(),"C-301: no frames yet: not slow")
	host._frame_ms=PackedInt32Array([300,300,300,300])
	verify(not host.frames_slow(),"C-301: four slow frames are not enough to tell")
	host._frame_ms.append(250)
	verify(host.frames_slow(),"C-301: five frames of 250–300 ms are slow")
	var phone:=PackedInt32Array();phone.resize(24);phone.fill(16)
	for stall in [800,600,450,300,700,900]:phone.append(stall)
	host._frame_ms=phone
	verify(not host.frames_slow(),"C-301: a phone's six shader stalls among its quick frames are not slow")
	host._frame_ms=PackedInt32Array([300,300,300,300,300]);host.slow_frame_ms=0
	verify(not host.frames_slow(),"C-301: slow_frame_ms 0 turns it off")
	host._frame_ms=PackedInt32Array();host.slow_frame_ms=100;host.software_renderer=true
	verify(host.frames_slow(),"C-301 (C-301#85): a software renderer's frames are slow from the first, its own quick")
	host.slow_frame_ms=0
	verify(not host.frames_slow(),"C-301: slow_frame_ms 0 turns a software renderer's off too")
	var names=host.SOFTWARE_RENDERERS
	for adapter in ["Android Emulator OpenGL ES Translator (ANGLE (Google, Vulkan 1.3.0 (SwiftShader Device (LLVM 10.0.0) (0x0000C0DE)), SwiftShader driver-5.0.0))",
		"llvmpipe (LLVM 15.0.7, 256 bits)"]:
		verify(host.is_software_renderer(adapter,names),"C-301: a software renderer by its name: "+adapter)
	for adapter in ["Maleoon 910","Mali-G78 MP24","Adreno (TM) 740","Apple M4",""]:
		verify(not host.is_software_renderer(adapter,names),"C-301: a GPU is no software renderer: "+adapter)
	verify(not host.is_software_renderer("SwiftShader Device",PackedStringArray([""])),"C-301: no names, none is software")
	var swiftshader:="ANGLE (Google, Vulkan 1.3.0 (SwiftShader Device (LLVM 10.0.0) (0x0000C0DE)), SwiftShader driver-5.0.0)"
	verify(host.slow_by_name("gl_compatibility",swiftshader,names),"C-301: under Compatibility a software renderer is slow by its name")
	for method in ["mobile","forward_plus"]:
		verify(not host.slow_by_name(method,"llvmpipe (LLVM 15.0.7, 256 bits)",names),
			"C-301#140: a software Vulkan is left to its frames: "+method)
	verify(not host.slow_by_name("gl_compatibility","Adreno (TM) 650",names),"C-301: a GPU under Compatibility is left to its frames")
	var slow=host._view.args.get(host.SLOW_FRAMES)
	verify(slow is Callable and slow.get_object()==host and slow.get_method()==&"frames_slow",
		"C-301: the parcel asks the host whether its frames are slow")
	host.queue_free();await process_frame

func _run() -> void:
	var router:=Router.new();var real_router:=RouterFixture.install(root,router)
	verify(root.get_node_or_null("AppRouter")==router,"fixture router is the one the host resolves")
	var host=Host.instantiate();host.view_factory=_factory;host.setup(args());router.top=host;root.add_child(host)
	verify(host._state=="ready","synchronous child ready is observed before returning from add_child")
	verify(host._view.args.preview_only==true,"child is explicitly presentation-only")
	verify(host._view.args.get(host.STAGED_BUILD)==true,"C-289: the child lays itself out off the main thread for the host")
	verify(host._loading==null and not host._panel.visible,"C-289: the loading layer goes once the parcel is up")
	var epoch:int=host._epoch
	host.suspend();verify(host._view.paused,"suspend reaches the 3D child")
	host.resume();verify(not host._view.paused,"resume restores this preview")
	_fixture_fail=true;host._open_view()
	verify(host._state=="error" and host._retry.visible,"synchronous error keeps a retry and return UI")
	verify(host._loading==null and host._panel.visible,"C-289: an error takes the loading layer away for the panel")
	host._ready_result({"dataset":args().dataset,"block_id":"p-A"},epoch)
	verify(host._state=="error","late ready from replaced scene is ignored")
	_fixture_fail=false;host._open_view();verify(host._state=="ready","retry builds a fresh preview")
	host._child_back(epoch);verify(not host._leaving,"late Back from replaced scene cannot close current preview")
	verify(host.is_back_navigation_locked(),"wrapper consumes system Back")
	host.is_back_navigation_locked();host._leave();await process_frame
	verify(router.pops==1,"button/system/child Back can pop only once")
	host.queue_free();await process_frame
	var bad=Host.instantiate();bad.view_factory=_factory
	var bad_args:=args();bad_args.preview_only=false;bad.setup(bad_args);root.add_child(bad)
	verify(bad._state=="error" and not is_instance_valid(bad._view),"gameplay mode is rejected before scene construction")
	bad_args=args();bad_args.block_id="p-B";bad.setup(bad_args);bad._open_view()
	verify(bad._state=="error" and not is_instance_valid(bad._view),"mismatched parcel context never constructs a scene")
	bad_args=args();bad_args.farm.dataset_version="sf-dynamic-farm-20261124-r5";bad.setup(bad_args);bad._open_view()
	verify(bad._state=="error" and not is_instance_valid(bad._view),"farm from another dataset release never constructs a scene")
	bad_args=args();bad_args.dataset="latest";bad_args.farm.dataset_version="latest";bad.setup(bad_args);bad._open_view()
	verify(bad._state=="error" and not is_instance_valid(bad._view),"malformed dataset version never constructs a scene")
	bad.queue_free()
	var next=Host.instantiate();next.view_factory=_factory
	var next_args:=args();next_args.dataset="sf-dynamic-farm-20261124-r5";next_args.farm.dataset_version="sf-dynamic-farm-20261124-r5"
	next.setup(next_args);root.add_child(next)
	verify(next._state=="ready","C-43: configured next dataset release opens the preview")
	next.queue_free();await process_frame
	await _surface_checks(router)
	await _loading_checks(router)
	await _slow_frame_checks(router)
	RouterFixture.restore(root,router,real_router)
	print("PREVIEW HOST ",checked-failed,"/",checked)
	quit(1 if failed else 0)
