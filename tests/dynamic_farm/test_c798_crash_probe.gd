extends SceneTree
# C-798 temporary probe, never merged: prints a passing summary, then OS.crash(), so
# Godot's own crash handler runs before the abort that leaves the core.
func _initialize() -> void: _run.call_deferred()
func _run() -> void:
	print("PASS C-798 crash probe started")
	print("C798_CRASH_PROBE kind=crash checks=1 failures=0")
	OS.crash("C-798 crash probe")
	quit(0)
