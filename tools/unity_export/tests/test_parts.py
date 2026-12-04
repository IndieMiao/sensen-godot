from pathlib import Path
import parts, naming

ASSET_YAML = """%YAML 1.1
%TAG !u! tag:yousandi.cn,2023:
--- !u!114 &11400000
MonoBehaviour:
  m_Name: ap_fakepart
  guid: 00112233445566778899aabbccddeeff
  attachType: 0
  partName: fakepart
  partType: 0
  mesh: {fileID: -1, guid: 00000000000000000000000000000000, type: 3}
  materials: []
  socketPrefab: {fileID: 0}
  postion: {x: 0, y: 0, z: 0}
  scale: {x: 1, y: 1, z: 1}
  rotation: {x: 0, y: 0, z: 0}
  thumbnail: {fileID: 0}
"""

def _make_unity_root(tmp_path):
    base_parts = tmp_path / "Assets/_Gensen/Characters/BaseCharacter/BaseParts"
    base_parts.mkdir(parents=True)
    (base_parts / "ap_fakepart.asset").write_text(ASSET_YAML, encoding="utf-8")
    return tmp_path

def test_forced_override_bypasses_key_mismatch(tmp_path):
    """forced 直接并入 ov，不依赖任何 key 匹配——即便 overrides 字典里挂着一个错误 key
    的条目（模拟 base_parts 文件名 slug 与 partName 解析出的 part_id 不一致的场景），
    forced 仍然生效。"""
    unity_root = _make_unity_root(tmp_path)
    forced_fbx = tmp_path / "SK_Forced.fbx"
    forced_fbx.touch()
    forced_folder = tmp_path / "tex"
    forced_folder.mkdir()

    report = parts.Report()
    registry = naming.SlugRegistry()
    overrides = {"fakepart00": {"fbx": "should-not-be-used.fbx"}}  # 错误 key，不应生效

    recipe = parts.build_recipe(unity_root, "ap_fakepart", 0, overrides, registry, report,
                                 forced={"fbx": str(forced_fbx), "folder": str(forced_folder)})

    assert recipe is not None
    assert not report.errors
    assert recipe["fbx"] == forced_fbx

def test_overrides_dict_wins_over_forced_for_same_key(tmp_path):
    """人工定点修正优先于通用注入：当 forced 与 overrides.json（按实际 part_id 命中）都给了
    同一个 key（如 fbx）时，以 overrides.json 为准——例如 base_parts 统统 forced 到
    SK_DtBase.fbx，但 glass0/hairhat0 这类 socket 挂载件的真实网格在别处，靠 overrides.json
    按 part_id 精确纠正。"""
    unity_root = _make_unity_root(tmp_path)
    forced_fbx = tmp_path / "SK_Forced.fbx"
    forced_fbx.touch()
    override_fbx = tmp_path / "SM_Correct.fbx"
    override_fbx.touch()
    forced_folder = tmp_path / "tex"
    forced_folder.mkdir()

    report = parts.Report()
    registry = naming.SlugRegistry()
    overrides = {"fakepart": {"fbx": str(override_fbx)}}  # part_id 与实际解析结果一致

    recipe = parts.build_recipe(unity_root, "ap_fakepart", 0, overrides, registry, report,
                                 forced={"fbx": str(forced_fbx), "folder": str(forced_folder)})

    assert recipe is not None
    assert not report.errors
    assert recipe["fbx"] == override_fbx

def test_forced_none_falls_back_to_overrides_dict(tmp_path):
    """forced 为 None（默认）时，行为与不传一致：仍走 overrides 字典按 part_id 查找。"""
    unity_root = _make_unity_root(tmp_path)
    override_fbx = tmp_path / "SK_FromOverrides.fbx"
    override_fbx.touch()

    report = parts.Report()
    registry = naming.SlugRegistry()
    overrides = {"fakepart": {"fbx": str(override_fbx)}}

    recipe = parts.build_recipe(unity_root, "ap_fakepart", 0, overrides, registry, report)

    assert recipe is not None
    assert recipe["fbx"] == override_fbx

def test_resolve_override_path_absolute(tmp_path):
    abs_path = str(tmp_path / "x.fbx")
    assert parts._resolve_override_path(abs_path, tmp_path / "unity") == Path(abs_path)

def test_resolve_override_path_relative(tmp_path):
    unity_root = tmp_path / "unity"
    assert parts._resolve_override_path("sub/x.fbx", unity_root) == unity_root / "sub/x.fbx"


def test_resolve_override_path_res_passthrough(tmp_path):
    """res:// 开头的 override 原样直通（指向 Godot 仓库内资产：不拼 unity_root、
    不进 _stage 拷贝）。eyes00→T_black 纯黑眼睛依赖此行为。"""
    v = parts._resolve_override_path("res://assets/avatar/common/T_black.png", tmp_path)
    assert v == "res://assets/avatar/common/T_black.png"
    assert isinstance(v, str)

def test_sample_id_names_a_new_part_from_the_same_asset(tmp_path):
    """samples.json 的 "id" 给同一个 Unity 资产另起新部件（SGODOT-229 NPC 专用变体）：原件与变体
    各自登记、互不冲突，overrides 按各自的 id 取。"""
    unity_root = _make_unity_root(tmp_path)
    plain_fbx = tmp_path / "SK_Plain.fbx"
    plain_fbx.touch()
    npc_fbx = tmp_path / "SK_Npc.fbx"
    npc_fbx.touch()
    report = parts.Report()
    registry = naming.SlugRegistry()
    overrides = {"fakepart": {"fbx": str(plain_fbx)}, "fakepart_npc_kai": {"fbx": str(npc_fbx)}}

    plain = parts.build_recipe(unity_root, "ap_fakepart", 0, overrides, registry, report)
    npc = parts.build_recipe(unity_root, "ap_fakepart", 0, overrides, registry, report, part_id="fakepart_npc_kai")

    assert not report.errors
    assert plain["id"] == "fakepart" and plain["fbx"] == plain_fbx
    assert npc["id"] == "fakepart_npc_kai" and npc["fbx"] == npc_fbx
    assert npc["slot"] == plain["slot"] and npc["unity_guid"] == plain["unity_guid"]

def test_sample_id_must_be_a_clean_slug_and_unique(tmp_path):
    unity_root = _make_unity_root(tmp_path)
    (tmp_path / "SK.fbx").touch()
    overrides = {"x": {"fbx": str(tmp_path / "SK.fbx")}}
    report = parts.Report()
    registry = naming.SlugRegistry()
    assert parts.build_recipe(unity_root, "ap_fakepart", 0, {}, registry, report, part_id="Bad Id") is None
    assert report.errors
    report = parts.Report()
    assert parts.build_recipe(unity_root, "ap_fakepart", 0, overrides, registry, report, part_id="x") is not None
    assert parts.build_recipe(unity_root, "ap_fakepart", 0, overrides, registry, report, part_id="x") is None   # 冲突
    assert any("冲突" in e for e in report.errors)

def _write_ap(unity_root, rel_dir, asset_name, part_name, guid):
    d = unity_root / rel_dir
    d.mkdir(parents=True, exist_ok=True)
    text = ASSET_YAML.replace("ap_fakepart", asset_name).replace("partName: fakepart", f"partName: {part_name}")
    (d / f"{asset_name}.asset").write_text(text.replace("00112233445566778899aabbccddeeff", guid), encoding="utf-8")

def test_asset_entry_names_a_part_whose_partname_is_empty(tmp_path):
    """partName 为空的部件（C-420 的 8 件）按 ap 资产名补名字，之后的路径修正按新 id 取。"""
    unity_root = _make_unity_root(tmp_path)
    _write_ap(unity_root, "Assets/_Gensen/Characters/AvatarPaks/skin11", "ap_shoes11", "", "")
    fbx = tmp_path / "SK_dt_skin11.fbx"
    fbx.touch()
    overrides = {"ap_shoes11": {"part_name": "shoes11", "unity_guid": "81d4358b03443c74d89a5520fc8b508c"},
                 "shoes11": {"fbx": str(fbx)}}
    report = parts.Report()
    recipe = parts.build_recipe(unity_root, "ap_shoes11", 0, overrides, naming.SlugRegistry(), report)
    assert not report.errors
    assert recipe["id"] == "shoes11" and recipe["fbx"] == fbx
    assert recipe["unity_guid"] == "81d4358b03443c74d89a5520fc8b508c"

def test_asset_entry_renames_a_part_that_reuses_another_partname(tmp_path):
    """ap_shoes16 的 partName 写成了 hairHat19：不补名字时和真正的 hairHat19 撞 id。"""
    unity_root = _make_unity_root(tmp_path)
    pak = "Assets/_Gensen/Characters/AvatarPaks/skin16"
    _write_ap(unity_root, pak, "ap_hairHat19", "hairHat19", "be78915efe97a384f816050a2cdcb7d2")
    _write_ap(unity_root, pak, "ap_shoes16", "hairHat19", "ecdf0443772d2114eb29c7625bfc3cce")
    (tmp_path / "SK.fbx").touch()
    overrides = {"hairhat19": {"fbx": str(tmp_path / "SK.fbx")}, "shoes16": {"fbx": str(tmp_path / "SK.fbx")}}
    registry = naming.SlugRegistry()
    report = parts.Report()
    assert parts.build_recipe(unity_root, "ap_hairHat19", 0, overrides, registry, report) is not None
    assert parts.build_recipe(unity_root, "ap_shoes16", 0, overrides, registry, report) is None
    assert any("冲突" in e for e in report.errors)
    report = parts.Report()
    overrides["ap_shoes16"] = {"part_name": "shoes16"}
    recipe = parts.build_recipe(unity_root, "ap_shoes16", 0, overrides, registry, report)
    assert not report.errors and recipe["id"] == "shoes16"

def test_unity_guid_comes_from_the_asset_field_first(tmp_path):
    """guid 字段有值时用字段；字段为空时用 Addressables 表补的 unity_guid；都没有时是空串而不是 "None"。"""
    unity_root = _make_unity_root(tmp_path)
    pak = "Assets/_Gensen/Characters/AvatarPaks/skin32"
    _write_ap(unity_root, pak, "ap_mask14", "mask14", "")
    _write_ap(unity_root, pak, "ap_mask15", "mask15", "")
    (tmp_path / "SK.fbx").touch()
    overrides = {"ap_mask14": {"unity_guid": "f2454e1e8693ca84f88cf8afa6394b45"},
                 "ap_fakepart": {"unity_guid": "ffffffffffffffffffffffffffffffff"}}
    for pid in ("mask14", "mask15", "fakepart"):
        overrides[pid] = {"fbx": str(tmp_path / "SK.fbx")}
    registry = naming.SlugRegistry()
    report = parts.Report()
    got = {a: parts.build_recipe(unity_root, a, 0, overrides, registry, report)["unity_guid"]
           for a in ("ap_mask14", "ap_mask15", "ap_fakepart")}
    assert not report.errors
    assert got == {"ap_mask14": "f2454e1e8693ca84f88cf8afa6394b45", "ap_mask15": "",
                   "ap_fakepart": "00112233445566778899aabbccddeeff"}

def test_find_ap_asset_matches_the_exact_file_name(tmp_path):
    """skin03/ap_hairhatgirl 与 skinBase01/ap_hairHatGirl 只差大小写，是两件不同的部件。"""
    unity_root = _make_unity_root(tmp_path)
    _write_ap(unity_root, "Assets/_Gensen/Characters/AvatarPaks/skin03", "ap_hairhatgirl", "hairHatGirl", "")
    _write_ap(unity_root, "Assets/_Gensen/Characters/AvatarPaks/skinBase01", "ap_hairHatGirl", "hairHatGirl", "")
    assert parts.find_ap_asset(unity_root, "ap_hairHatGirl").parent.name == "skinBase01"
    assert parts.find_ap_asset(unity_root, "ap_hairhatgirl").parent.name == "skin03"
    assert parts.find_ap_asset(unity_root, "ap_HAIRHATGIRL") is None

def test_socket_offset_is_mirrored_into_godot_axes(tmp_path):
    """Unity 导入 FBX 时取反 X：部件偏移的位置取反 x，欧拉角取反 y、z；全零偏移仍是全零（不出现 -0.0）。"""
    unity_root = _make_unity_root(tmp_path)
    pak = "Assets/_Gensen/Characters/AvatarPaks/skin53"
    _write_ap(unity_root, pak, "ap_backpack31", "backpack31", "")
    _write_ap(unity_root, pak, "ap_backpack32", "backpack32", "")
    p = unity_root / pak / "ap_backpack31.asset"
    p.write_text(p.read_text(encoding="utf-8").replace("attachType: 0", "attachType: 1").replace("partType: 0", "partType: 8")
                 .replace("postion: {x: 0, y: 0, z: 0}", "postion: {x: 0.05, y: 0.036, z: 0.067}")
                 .replace("rotation: {x: 0, y: 0, z: 0}", "rotation: {x: 0.71, y: 1.58, z: 311.6}")
                 .replace("scale: {x: 1, y: 1, z: 1}", "scale: {x: 0.9, y: 0.9, z: 0.9}"), encoding="utf-8")
    q = unity_root / pak / "ap_backpack32.asset"
    q.write_text(q.read_text(encoding="utf-8").replace("attachType: 0", "attachType: 1").replace("partType: 0", "partType: 8"),
                 encoding="utf-8")
    (tmp_path / "SM.fbx").touch()
    overrides = {pid: {"fbx": str(tmp_path / "SM.fbx")} for pid in ("backpack31", "backpack32")}
    registry = naming.SlugRegistry()
    report = parts.Report()
    moved = parts.build_recipe(unity_root, "ap_backpack31", 0, overrides, registry, report)["offset"]
    still = parts.build_recipe(unity_root, "ap_backpack32", 0, overrides, registry, report)["offset"]
    assert moved == {"pos": [-0.05, 0.036, 0.067], "rot": [0.71, -1.58, -311.6], "scale": [0.9, 0.9, 0.9]}
    assert still == {"pos": [0.0, 0.0, 0.0], "rot": [0.0, 0.0, 0.0], "scale": [1.0, 1.0, 1.0]}
    assert str(still["pos"]) == "[0.0, 0.0, 0.0]"
