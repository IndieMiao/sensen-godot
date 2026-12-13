extends SceneTree
# C-798 temporary probe, never merged: prints a passing summary, then sends itself
# SIGABRT, like C-781's abort at exit, so the merge check's crash stack path runs once.
func _initialize() -> void: _run.call_deferred()
func _run() -> void:
	print("PASS C-798 abort probe started")
	print("C798_CRASH_PROBE kind=abort checks=1 failures=0")
	OS.execute("kill", ["-ABRT", str(OS.get_process_id())])
	quit(0)
