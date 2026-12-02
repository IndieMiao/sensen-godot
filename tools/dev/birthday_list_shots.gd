extends Node
## 注册资料步生日下拉的桌面截图（SEN-C-320）：年、月、日三个列表最多 6 行、其余滚动；没选年份时停在今年 − 25，
## 选过后停在已选项。动态农场的 v3 外观（英文）与主农场的经典外观各拍一组；row_h 是列表一行的高度（SEN-C-325：两种外观
## 都是 44）。不联网：用 SENSEN_OFFLINE=1 启动。
##
##   BIRTHDAY_SHOTS=/tmp/out SENSEN_OFFLINE=1 SENSEN_LANGUAGE=en godot --path . --resolution 360x800 \
##     tools/dev/ui_preview.tscn -- res://tools/dev/birthday_list_shots.tscn notch

const OptionRows := preload("res://scenes/account/option_rows.gd")

var out := "/tmp/birthday_list_shots"

func _ready() -> void:
	out = OS.get_environment("BIRTHDAY_SHOTS") if OS.has_environment("BIRTHDAY_SHOTS") else out
	DirAccess.make_dir_recursive_absolute(out)
	Net.account.token = "preview"
	Net.account.user_id = "preview"
	Net.account.email = "ada@example.com"
	for look in [["v3", true], ["classic", false]]:
		var p := AccountPanel.open(self, "profile", "", look[1], look[1])
		await _frames(4)
		(p.find_child("Nickname", true, false) as LineEdit).text = "Ada"
		var month := p.find_child("Month", true, false) as OptionButton
		var day := p.find_child("Day", true, false) as OptionButton
		var year := p.find_child("Year", true, false) as OptionButton
		await _shot("%s/%s_0_profile.png" % [out, look[0]])
		await _list(year, "%s/%s_1_year_unpicked.png" % [out, look[0]])
		await _list(month, "%s/%s_2_month_unpicked.png" % [out, look[0]])
		await _list(day, "%s/%s_3_day_unpicked.png" % [out, look[0]])
		year.select(p._year_item(1990))
		month.select(7)
		day.select(18)
		await _list(year, "%s/%s_4_year_1990.png" % [out, look[0]])
		await _list(month, "%s/%s_5_month_july.png" % [out, look[0]])
		await _list(day, "%s/%s_6_day_18.png" % [out, look[0]])
		await _dragged(year, "%s/%s_7_year_dragging.png" % [out, look[0]])
		p.queue_free()
		await _frames(2)
	get_tree().quit()

func _list(o: OptionButton, path: String) -> void:
	o.show_popup()
	await _shot(path)
	var list := o.get_popup()
	var bar := (list.find_children("*", "ScrollContainer", true, false)[0] as ScrollContainer).get_v_scroll_bar()
	print("birthday_list_shots: %s rows=%.2f row_h=%.1f middle=%s size=%s" % [o.name, OptionRows.rows_shown(o),
		bar.max_value / o.item_count, o.get_item_text(OptionRows.middle_item(o)), list.size])
	list.hide()
	await _frames(2)

## The year list mid-drag (V-1032): a finger pressed low in the list and moved up half its height, not lifted yet.
func _dragged(o: OptionButton, path: String) -> void:
	o.show_popup()
	await _frames(4)
	var list := o.get_popup()
	var from := Vector2(list.position) + Vector2(list.size.x * 0.5, list.size.y * 0.75)
	var before := o.get_item_text(OptionRows.middle_item(o))
	_mouse(from, true)
	for k in 8:
		await _frames(1)
		_mouse(from - Vector2(0, list.size.y * 0.5 * (k + 1) / 8.0), true, true)
	await _shot(path)
	print("birthday_list_shots: dragging %s -> %s, selected %d" % [before, o.get_item_text(OptionRows.middle_item(o)), o.selected])
	await get_tree().create_timer(0.2).timeout
	_mouse(from - Vector2(0, list.size.y * 0.5), false)
	await _frames(2)
	print("birthday_list_shots: lifted, open %s, selected %d" % [list.visible, o.selected])
	list.hide()
	await _frames(2)

func _mouse(at: Vector2, down: bool, move := false) -> void:
	var e: InputEventMouse
	if move:
		e = InputEventMouseMotion.new()
	else:
		e = InputEventMouseButton.new()
		(e as InputEventMouseButton).button_index = MOUSE_BUTTON_LEFT
		(e as InputEventMouseButton).pressed = down
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if down else 0
	e.position = at
	e.global_position = at
	get_viewport().push_input(e, true)

func _frames(n: int) -> void:
	for i in n: await get_tree().process_frame

func _shot(path: String) -> void:
	await _frames(6)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("birthday_list_shots: ", path)
