extends GdUnitTestSuite
## SEN-C-427: another player's on-demand part could not be downloaded. The room says the copy PM set (C-427#5) once,
## quiet again until a download succeeds; not for a pack over the ask size or a process without the pack service; the
## shown rigs still waiting ask for their packs again every RETRY_S.

const OnlineCrowd := preload("res://modules/net/online_crowd.gd")

## A shown rig as far as the crowd's retry and frame need it.
class FakeRig extends RefCounted:
	var retries := 0
	func retry_downloads() -> void: retries += 1
	func is_busy() -> bool: return false

var crowd: Node3D
var said: Array = []

func before_test() -> void:
	crowd = auto_free(OnlineCrowd.new())
	add_child(crowd)
	said = []
	crowd.download_failed.connect(func(text): said.append(text))

func test_a_failed_download_is_said_once_until_one_succeeds() -> void:
	crowd._on_download_failed(&"cloth", "cloth1_2", "NETWORK")
	crowd._on_download_failed(&"hairHat", "hairhat21", "NETWORK")
	assert_array(said).is_equal(["Download failed. Please try again."])
	Avatar.loader.pack_ready.emit("skin01")
	crowd._on_download_failed(&"cloth", "cloth1_2", "HTTP_404")
	assert_array(said).is_equal(["Download failed. Please try again.", "Download failed. Please try again."])

func test_no_toast_for_a_pack_that_asks_first_or_no_pack_service() -> void:
	crowd._on_download_failed(&"cloth", "cloth1_2", "NEEDS_CONFIRMATION")
	crowd._on_download_failed(&"cloth", "cloth1_2", "DISABLED")
	assert_array(said).is_empty()

func test_shown_rigs_ask_again_every_retry_interval() -> void:
	var shown := FakeRig.new()
	var spare := FakeRig.new()
	var root := Node3D.new()
	crowd.add_child(root)
	crowd.rigs.append({"id": 3, "rig": shown, "root": root})
	crowd.rigs.append({"id": -1, "rig": spare, "root": root})
	crowd.step(OnlineCrowd.RETRY_S - 1.0, Vector3.ZERO)
	assert_int(shown.retries).is_equal(0)
	crowd.rigs[0].id = 3
	crowd.step(1.0, Vector3.ZERO)
	assert_int(shown.retries).is_equal(1)
	assert_int(spare.retries).is_equal(0)
