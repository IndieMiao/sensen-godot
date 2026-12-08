extends GdUnitTestSuite

const TABLE := preload("res://modules/avatar/data/slot_table.tres")

func test_has_14_slots() -> void:
	assert_int(TABLE.slots.size()).is_equal(14)

func test_required_slots_have_defaults() -> void:
	for s in TABLE.slots:
		if s.required:
			assert_str(s.default_part).is_not_empty()

func test_lookup() -> void:
	assert_object(TABLE.slot(&"cloth")).is_not_null()
	assert_object(TABLE.slot(&"nope")).is_null()

func test_default_config_covers_all_slots() -> void:
	var cfg := TABLE.default_config()
	assert_int(cfg.slots.size()).is_equal(14)
	assert_str(cfg.slots[&"body"]).is_equal("body00")
	assert_str(cfg.slots[&"backpack"]).is_equal("")

## 导出安卓包时 Godot 会重存资源，跳过和脚本默认值“相等”的属性。脚本默认值的类型和声明不一致时（例如
## PackedStringArray 写 = []，记下的是普通 Array），非空的值也会被当成默认值丢掉：SEN-C-571 的
## thumb_back_parts 在编辑器、测试里都在，进了安卓包就没了。这里要求每个存盘属性的默认值类型和声明一致。
func test_stored_property_defaults_match_declared_types() -> void:
	for script: Script in [TABLE.get_script(), TABLE.slots[0].get_script()]:
		for prop in script.get_script_property_list():
			if not (prop.usage & PROPERTY_USAGE_STORAGE):
				continue
			var d: Variant = script.get_property_default_value(prop.name)
			if d == null:
				continue
			assert_int(typeof(d)).override_failure_message("%s.%s 的默认值类型 %s 和声明的 %s 不一致" % [
				script.resource_path.get_file(), prop.name, type_string(typeof(d)), type_string(prop.type)]).is_equal(prop.type)
