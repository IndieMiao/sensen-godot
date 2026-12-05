"""整批转换（batch.py，SEN-C-429）：用假的快照目录核对模型、贴图的认法。"""
import json
from pathlib import Path
import batch, naming, parts

AP = """%YAML 1.1
%TAG !u! tag:yousandi.cn,2023:
--- !u!114 &11400000
MonoBehaviour:
  m_Name: ap_{name}
  guid: {guid}
  attachType: {attach}
  partName: {name}
  partType: {ptype}
  mesh: {mesh}
  materials: []
  socketPrefab: {{fileID: 0}}
  postion: {{x: 0.1, y: 0, z: 0}}
  scale: {{x: 1, y: 1, z: 1}}
  rotation: {{x: 0, y: 30, z: 0}}
  thumbnail: {{fileID: 0}}
"""
CLOTH, SHOES, HAIR, BAG = 3, 4, 2, 6


def fbx(path: Path, *meshes):
    """只有文件头和 Model 节点名的“FBX”，够 fbx_mesh_names 读。"""
    path.parent.mkdir(parents=True, exist_ok=True)
    body = b"".join(b"\x00\x10" + m.encode() + b"\x00\x01Model\x05\x00\x00\x00Mesh" for m in meshes)
    path.write_bytes(b"Kaydara FBX Binary  \x00" + body)


def ap(pak: Path, name: str, ptype: int, guid: str, mesh_guid: str = None):
    mesh = f"{{fileID: 1, guid: {mesh_guid}, type: 3}}" if mesh_guid else "{fileID: 0}"
    (pak / f"ap_{name}.asset").write_text(
        AP.format(name=name, guid=guid, attach=0 if mesh_guid else 1, ptype=ptype, mesh=mesh), encoding="utf-8")


def touch(path: Path):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.touch()


def snapshot(tmp: Path) -> Path:
    char = tmp / batch.CHAR
    base = char / "BaseCharacter"
    (base / "BaseParts").mkdir(parents=True)
    fbx(base / "Models/SK_DtBase.fbx", "body", "cloth", "shoes")
    ap(base / "BaseParts", "cloth00", CLOTH, "b" * 32, "d" * 32)
    touch(base / "Texture/T_base_boy_cloth_D.png")
    # 一个套装包：主目录有模型，变体目录只有贴图；另带一件背饰用的蒙皮模型（不该被衣服拿到）。
    skin = char / "AvatarPaks/skin07"
    fbx(skin / "skin07/SK_dt_skin07.fbx", "body", "cloth", "shoes_mod")
    fbx(skin / "skin07/SK_backpack9.fbx", "backpack", "cloth")
    fbx(skin / "skin07/SM_hairHat5.fbx", "hairHat")
    for f in ("skin07/T_skin07_cloth_D.png", "skin07/T_skin07_cloth_1_D.png", "skin07_1/T_skin07_1_cloth_D.png",
              "skin07/T_skin07_hair_D.png", "skin07/T_skin07_hairHat_2_D.png", "skin00_1/T_base_1_cloth_D.png",
              "skin07/T_skin07_shoes_D 1.png"):
        touch(skin / f)
    ap(skin, "cloth7", CLOTH, "1" * 32, "e" * 32)
    ap(skin, "cloth7_1", CLOTH, "2" * 32, "e" * 32)
    ap(skin, "shoes7", SHOES, "3" * 32, "e" * 32)
    ap(skin, "cloth0_1", CLOTH, "4" * 32, "d" * 32)    # 基础角色的换色件，模型是 SK_DtBase
    ap(skin, "hairHat5", HAIR, "5" * 32)
    ap(skin, "hairHat5_2", HAIR, "6" * 32)
    # 配饰包：每个型号一个子目录；bag2_1 是 skin07 那件斜挎包的换色，模型在 skin07。
    bags = char / "AvatarPaks/messengerBag"
    fbx(bags / "messengerBag3/messengerBag3.fbx", "messengerBag3")
    fbx(bags / "messengerBag4/SM_messengerBag4.fbx", "messengerBag")
    touch(bags / "messengerBag3/T_messengerBag3_D.png")
    touch(bags / "messengerBag3/T_messengerBag3_1_D.png")
    touch(bags / "messengerBag4/T_messengerBag4_1_D.png")
    touch(bags / "messengerBag2/T_skin07_messengerBag_1_D.png")
    ap(bags, "messengerBag3", BAG, "7" * 32, "f" * 32)
    ap(bags, "messengerBag3_1", BAG, "8" * 32, "f" * 32)
    ap(bags, "messengerBag2_1", BAG, "9" * 32, "a" * 32)
    fbx(skin / "skin07/SK_dt_skin07.fbx", "body", "cloth", "shoes_mod", "messengerBag")
    ap(skin, "messengerBag2", BAG, "c" * 32, "a" * 32)
    touch(skin / "skin07/T_skin07_messengerBag_D.png")
    return tmp


def rows_by_id(tmp, dirs, overrides=None, skip=None):
    report = parts.Report()
    recipes, rows = batch.Batch(tmp, overrides or {}).recipes(dirs, naming.SlugRegistry(), report, skip or {})
    return {r["id"]: r for r in recipes}, {r.get("id") or r["asset"]: r for r in rows}, report


def test_variant_and_model_numbers():
    assert batch.variant_of("hairHat12_2") == ("hairHat12", 2)
    assert batch.variant_of("cloth25") == ("cloth25", 0)
    assert batch.model_number("hairHat09") == "9"
    assert batch.model_number("hairHatGirl") is None


def test_fbx_mesh_names_and_prefab_ids(tmp_path):
    fbx(tmp_path / "a.fbx", "cloth", "shoes_mod")
    assert batch.fbx_mesh_names(tmp_path / "a.fbx") == ["cloth", "shoes_mod"]
    (tmp_path / "b.fbx").write_text("; FBX ascii")
    assert batch.fbx_mesh_names(tmp_path / "b.fbx") == []
    text = "--- !u!1001 &5\nPrefabInstance:\n  m_SourcePrefab: {fileID: 3, guid: " + "0" * 32 + "}\n--- !u!1 &9\n"
    assert batch.prefab_object_ids(text) == {5, 9, 5 ^ 3}   # 嵌套实例：实例编号 XOR 源对象编号


def test_pick_prefers_the_variant_number_then_the_model_folder(tmp_path):
    pak = snapshot(tmp_path) / batch.CHAR / "AvatarPaks/skin07"
    files = sorted(pak.rglob("T_*_D*.png"))
    pick = lambda slot, name: batch.pick(files, slot, name, pak)[0].relative_to(pak).as_posix()
    assert pick("cloth", "cloth7") == "skin07/T_skin07_cloth_D.png"          # 原色件不拿带编号的
    assert pick("cloth", "cloth7_1") == "skin07_1/T_skin07_1_cloth_D.png"     # 变体目录里的胜过主目录的 _1
    assert pick("cloth", "cloth0_1") == "skin00_1/T_base_1_cloth_D.png"      # 型号 0 的目录胜过包名目录
    assert pick("hairHat", "hairHat5") == "skin07/T_skin07_hair_D.png"       # hair 也算发型
    assert pick("hairHat", "hairHat5_2") == "skin07/T_skin07_hairHat_2_D.png"
    assert pick("shoes", "shoes7") == "skin07/T_skin07_shoes_D 1.png"        # Unity 重名后缀照收
    assert batch.pick(files, "glass", "glass1", pak) == (None, [])


def test_recipes_find_the_model_shared_by_a_mesh_guid(tmp_path):
    snapshot(tmp_path)
    recipes, rows, report = rows_by_id(tmp_path, ["skin07", "messengerBag"])
    assert not report.errors, report.errors
    name = lambda pid: Path(recipes[pid]["fbx"]).name
    assert name("cloth7") == name("cloth7_1") == "SK_dt_skin07.fbx"         # 不是 SK_backpack9
    assert (name("shoes7"), recipes["shoes7"]["mesh_name"]) == ("SK_dt_skin07.fbx", "shoes_mod")
    assert name("cloth0_1") == "SK_DtBase.fbx"
    assert (name("messengerbag3"), recipes["messengerbag3"]["mesh_name"]) == ("messengerBag3.fbx", "messengerBag3")
    assert name("messengerbag2_1") == "SK_dt_skin07.fbx"                    # 换色件的模型在原件所在的包
    assert Path(recipes["messengerbag2_1"]["materials"][0]["albedo"]).name == "T_skin07_messengerBag_1_D.png"
    assert Path(recipes["messengerbag3_1"]["materials"][0]["albedo"]).name == "T_messengerBag3_1_D.png"   # 不拿 4 的
    assert name("hairhat5_2") == "SM_hairHat5.fbx"
    hat = recipes["hairhat5"]
    assert hat["attach"] == "socket" and hat["offset"]["pos"] == [-0.1, 0.0, 0.0]
    assert hat["offset"]["rot"] == [0.0, -30.0, 0.0]
    assert {r["pack"] for r in recipes.values()} == {"skin07", "messengerbag"}


def test_builtin_pending_and_override_entries(tmp_path):
    snapshot(tmp_path)
    pending = f"{batch.CHAR}/AvatarPaks/skin07/ap_hairHat5_2.asset"
    albedo = f"{batch.CHAR}/AvatarPaks/skin07/skin07/T_skin07_cloth_1_D.png"
    recipes, rows, _ = rows_by_id(tmp_path, ["BaseCharacter", "skin07"],
                                  {"_pending": {pending: "待定"}, "cloth7_1": {"albedo": albedo},
                                   "hairhat5": {"blend": "alpha"}}, {"1" * 32: "cloth7"})
    assert rows["cloth7"]["status"] == "builtin" and "cloth7" not in recipes
    assert rows["cloth00"]["status"] == "ok"
    assert rows[pending]["status"] == "pending" and "hairhat5_2" not in recipes
    assert Path(recipes["cloth7_1"]["materials"][0]["albedo"]).name == "T_skin07_cloth_1_D.png"
    # SEN-C-455：overrides 指定整件按透明画，结果记成近似
    assert recipes["hairhat5"]["materials"][0]["blend"] == "alpha"
    assert rows["hairhat5"]["material_status"] == "approx" and "alpha" in rows["hairhat5"]["material_notes"][-1]
    assert "blend" not in recipes["cloth7_1"]["materials"][0]
    assert "double_sided" not in recipes["hairhat5"]["materials"][0]


def test_override_double_sided(tmp_path):
    # SEN-C-457：overrides 指定双面；能转的记成近似，没找到材质、转不了的状态不变，只多一条说明
    snapshot(tmp_path)
    recipes, rows, report = rows_by_id(tmp_path, ["skin07"], {"hairhat5": {"double_sided": True}})
    assert recipes["hairhat5"]["materials"][0]["double_sided"] is True
    assert rows["hairhat5"]["material_status"] == "no_material"
    assert rows["hairhat5"]["material_notes"][-1] == "overrides.json 指定双面"
    assert any("hairhat5: overrides.json 指定双面" in w for w in report.warnings)
    assert "double_sided" not in recipes["hairhat5_2"]["materials"][0]


def test_override_surfaces_and_extra_models(tmp_path):
    # SEN-C-461：多材质件按 overrides 每块面配材质（null 是按文件名认出的那个）；挂点件可带附带模型，按静态挂件转
    snapshot(tmp_path)
    skin = f"{batch.CHAR}/AvatarPaks/skin07/skin07"
    recipes, rows, report = rows_by_id(tmp_path, ["skin07"], {
        "cloth7": {"surfaces": [{"albedo": f"{skin}/T_skin07_cloth_1_D.png", "blend": "alpha"}, None]},
        "hairhat5": {"extra_models": [{"fbx": f"{skin}/SK_backpack9.fbx",
                                       "surfaces": [{"albedo": f"{skin}/T_skin07_shoes_D 1.png"}]}]}})
    mats = recipes["cloth7"]["materials"]
    assert len(mats) == 2 and Path(mats[0]["albedo"]).name == "T_skin07_cloth_1_D.png" and mats[0]["blend"] == "alpha"
    assert mats[1]["albedo"].name == "T_skin07_cloth_D.png" and "blend" not in mats[1]
    assert "第 0 块面按 overrides.json：没有材质、T_skin07_cloth_1_D.png（主着色器）" in rows["cloth7"]["material_notes"]
    assert len(recipes["shoes7"]["materials"]) == 1 and "extra_models" not in recipes["shoes7"]
    extra = recipes["hairhat5"]["extra_models"]
    assert [Path(e["fbx"]).name for e in extra] == ["SK_backpack9.fbx"]
    assert Path(extra[0]["materials"][0]["albedo"]).name == "T_skin07_shoes_D 1.png"
    assert len(recipes["hairhat5"]["materials"]) == 1 and "extra_models" not in recipes["hairhat5_2"]
    assert any(w.startswith("hairhat5: 多材质按 overrides.json：附带模型 SK_backpack9.fbx") for w in report.warnings)
    # 附带模型只给挂点件
    _, rows, report = rows_by_id(tmp_path, ["skin07"], {"cloth7": {"extra_models": [
        {"fbx": f"{skin}/SK_backpack9.fbx", "surfaces": [None]}]}})
    assert rows["cloth7"]["status"] == "error" and any("extra_models 只给静态挂件用" in e for e in report.errors)


def test_override_moves_a_socket_part(tmp_path):
    # SEN-C-457：挂点件的位置可在 overrides 里按 Unity 坐标改写，旋转照旧取 ap_*.asset；报告里记一笔
    snapshot(tmp_path)
    recipes, _, report = rows_by_id(tmp_path, ["skin07"], {"hairhat5": {"postion": {"x": 0.02, "y": 0.04, "z": 0.1}}})
    assert recipes["hairhat5"]["offset"]["pos"] == [-0.02, 0.04, 0.1]
    assert recipes["hairhat5"]["offset"]["rot"] == [0.0, -30.0, 0.0]
    assert recipes["hairhat5_2"]["offset"]["pos"] == [-0.1, 0.0, 0.0]
    assert any("hairhat5: 挂点位置" in w for w in report.warnings)


def test_batch_file(tmp_path):
    good = tmp_path / "b.json"
    good.write_text(json.dumps({"version": 1, "dirs": ["skin01"]}))
    assert batch.load_batch(good)["dirs"] == ["skin01"]
    shipped = batch.load_batch(Path(__file__).resolve().parent.parent / "batch1.json")
    assert len(shipped["dirs"]) == len(set(shipped["dirs"])) == 54


def test_pack_source_textures_dir_is_lowercase():
    # SEN-C-443：Godot 的 FBX 导入按小写 textures/ 找贴图，包里的目录必须同样小写。
    import convert
    assert convert.pack_source_rel(Path("AvatarPaks/skin94/skin94/Textures/T_skin94_cloth_D.png")) == \
        Path("AvatarPaks/skin94/skin94/textures/T_skin94_cloth_D.png")
    assert convert.pack_source_rel(Path("AvatarPaks/skin01/skin01/T_skin01_cloth_D.png")) == \
        Path("AvatarPaks/skin01/skin01/T_skin01_cloth_D.png")
    assert convert.pack_source_rel(Path("A/TEXTURES/x/SK_Textures.fbx")) == Path("A/textures/x/SK_Textures.fbx")


BACKPACK = 8


def rig_fbx(path: Path, meshes=(), limbs=(), skinned=False, animated=False, materials=1):
    """够 fbx_info 读的“FBX”：Model 节点（网格、骨骼）、蒙皮 Cluster、动画曲线、材质（SEN-C-456）。"""
    path.parent.mkdir(parents=True, exist_ok=True)
    body = b"".join(b"\x00\x10" + m.encode() + b"\x00\x01Model\x05\x00\x00\x00Mesh" for m in meshes)
    body += b"".join(b"\x00\x10" + j.encode() + b"\x00\x01Model\x08\x00\x00\x00LimbNode" for j in limbs)
    body += b"\x00\x10skin\x00\x01SubDeformerS\x07\x00\x00\x00Cluster" if skinned else b""
    body += b"\x00\x10\x00\x01AnimCurveS\x00\x00\x00\x00" if animated else b""
    body += b"".join(b"\x00\x10mat%d\x00\x01Material" % k for k in range(materials if meshes else 0))
    path.write_bytes(b"Kaydara FBX Binary  \x00" + body)


def test_fbx_info_reads_bones_skin_and_animation(tmp_path):
    rig_fbx(tmp_path / "SK_a.fbx", ["backpack01_mod"], ["root_jnt", "tail_jnt"], skinned=True, materials=2)
    rig_fbx(tmp_path / "AS_a.fbx", [], ["root_jnt"], animated=True)
    sk, anim = batch.fbx_info(tmp_path / "SK_a.fbx"), batch.fbx_info(tmp_path / "AS_a.fbx")
    assert (sk["meshes"], sk["limbs"], sk["skinned"], sk["animated"], sk["materials"]) == \
        ({"backpack01_mod"}, {"root_jnt", "tail_jnt"}, True, False, 2)
    assert (anim["meshes"], anim["limbs"], anim["skinned"], anim["animated"]) == (set(), {"root_jnt"}, False, True)
    (tmp_path / "b.fbx").write_text("; FBX ascii")
    assert batch.fbx_info(tmp_path / "b.fbx")["limbs"] == set()


ANIMATOR = """--- !u!95 &7
Animator:
  serializedVersion: 6
  m_Avatar: {fileID: 0}
  m_Controller: {fileID: 9100000, guid: 7f08985880e5d6e40a2960c26fb6b829, type: 2}
"""


def test_prefab_animator_and_nested_names():
    assert batch.prefab_has_animator(ANIMATOR)
    assert not batch.prefab_has_animator(ANIMATOR.replace("{fileID: 9100000, guid: 7f08985880e5d6e40a2960c26fb6b829, type: 2}",
                                                          "{fileID: 0}"))
    variant = ("    - target: {fileID: 5, guid: " + "0" * 32 + ", type: 3}\n      propertyPath: m_Controller\n      value: \n"
               "      objectReference: {fileID: 9100000, guid: " + "1" * 32 + ", type: 2}\n")
    assert batch.prefab_has_animator(variant)
    names = "      propertyPath: m_Name\n      value: SM_backpack49\n--\n      propertyPath: m_Name\n      value: SK_backpack49\n"
    assert batch.prefab_names(names) == ["SM_backpack49", "SK_backpack49"]


def rig_snapshot(tmp: Path) -> Path:
    snapshot(tmp)
    char = tmp / batch.CHAR
    prop = char / "AvatarPaks/prop01"
    rig_fbx(prop / "backpack1/SK_backpack01.fbx", ["backpack01_mod"], ["root_jnt", "tail_jnt", "end_jnt"], skinned=True)
    rig_fbx(prop / "backpack1/AS_backpack01_idle01.fbx", [], ["root_jnt", "tail_jnt"], animated=True)
    rig_fbx(prop / "backpack1/AS_other.fbx", [], ["wing_jnt"], animated=True)      # 别的骨骼，不是它的
    rig_fbx(prop / "backpack1/AS_bigger.fbx", [], ["root_jnt", "tail_jnt", "end_jnt", "x_jnt"], animated=True)  # 多出模型没有的骨骼
    touch(prop / "backpack1/T_backpack01_D.png")
    ap(prop, "backpack1", BACKPACK, "1" * 32)
    rig_fbx(prop / "backpack2/SK_backpack02.fbx", ["backpack02"], ["root_jnt"], skinned=True)   # 没有待机动画
    touch(prop / "backpack2/T_backpack02_D.png")
    ap(prop, "backpack2", BACKPACK, "2" * 32)
    return tmp


def test_a_rigged_socket_part_gets_its_idle_animation(tmp_path):
    rig_snapshot(tmp_path)
    recipes, rows, report = rows_by_id(tmp_path, ["prop01", "skin07"])
    bag = recipes["backpack1"]
    assert (bag["attach"], bag["tier"], bag["rig"]) == ("socket", 1, True)
    assert Path(bag["fbx"]).name == "SK_backpack01.fbx"
    assert Path(bag["anim_fbx"]).name == "AS_backpack01_idle01.fbx"   # 骨骼全在模型里的优先
    assert rows["backpack1"]["rig"] == "animated" and rows["backpack1"]["anim"].endswith("AS_backpack01_idle01.fbx")
    # 没有待机动画的按静态挂件转（和以前一样），记进报告
    plain = recipes["backpack2"]
    assert (plain["tier"], "rig" in plain, "anim_fbx" in plain) == (0, False, False)
    assert rows["backpack2"]["rig"] == "static" and "找不到待机动画" in rows["backpack2"]["rig_notes"][-1]
    assert any(w.startswith("backpack2: 找不到待机动画") for w in report.warnings)
    # 静态挂件的配方不多任何键
    assert set(recipes["hairhat5"]) == {"id", "slot", "attach", "tier", "pack", "unity_guid", "offset", "thumb_src", "fbx",
                                        "src_files", "mesh_name", "materials"}
    assert "rig" not in rows["hairhat5"]


def test_the_idle_is_picked_by_bones_and_overrides_win(tmp_path):
    rig_snapshot(tmp_path)
    prop = tmp_path / batch.CHAR / "AvatarPaks/prop01"
    b = batch.Batch(tmp_path, {})
    model = prop / "backpack1/SK_backpack01.fbx"
    # 一个目录两件挂件（skin29 的 backpack14@idle、hairHat37@idle）：按骨骼分开
    rig_fbx(prop / "backpack1/hairHat37@idle.fbx", [], ["hair_jnt"], animated=True)
    assert b.pick_anim(model, None, "backpack1") == (prop / "backpack1/AS_backpack01_idle01.fbx", [])
    _, rig = b.rig(model, None, "backpack1", {"anim": f"{batch.CHAR}/AvatarPaks/prop01/backpack1/AS_bigger.fbx"},
                   "backpack1", parts.Report())
    assert rig["anim"].name == "AS_bigger.fbx" and "x_jnt" in rig["notes"][-1]


def test_a_prefab_nesting_the_skinned_model_uses_it(tmp_path):
    rig_snapshot(tmp_path)
    skin = tmp_path / batch.CHAR / "AvatarPaks/skin07/skin07"
    rig_fbx(skin / "SM_backpack49.fbx", ["backpack"], [])
    rig_fbx(skin / "SK_backpack49.fbx", ["backpack"], ["seat", "ribbon_jnt"], skinned=True, materials=2)
    rig_fbx(skin / "AS_Prop_backpack49_Idle_01.fbx", [], ["seat", "ribbon_jnt"], animated=True)
    prefab = skin / "SM_backpack49.prefab"
    prefab.write_text("      propertyPath: m_Name\n      value: SM_backpack49\n      propertyPath: m_Name\n"
                      "      value: SK_backpack49\n" + ANIMATOR + "--- !u!198 &3\nParticleSystem:\n", encoding="utf-8")
    report = parts.Report()
    fbx, rig = batch.Batch(tmp_path, {}).rig(skin / "SM_backpack49.fbx", prefab, "backpack49", {}, "backpack49", report)
    assert fbx.name == "SK_backpack49.fbx" and rig["result"] == "animated"
    assert rig["anim"].name == "AS_Prop_backpack49_Idle_01.fbx"
    assert rig["notes"] == ["预制体里嵌的是 SK_backpack49.fbx，用它（不用 SM_backpack49.fbx）", "预制体上的粒子特效不做（第四批）",
                            "模型有 2 个材质，管线一件只配一个"]
    # 静态模型、预制体没有 Animator：不当挂件动画看
    assert batch.Batch(tmp_path, {}).rig(skin / "SM_backpack49.fbx", None, "backpack49", {}, "x", report) == \
        (skin / "SM_backpack49.fbx", None)


def test_batch3_file():
    shipped = batch.load_batch(Path(__file__).resolve().parent.parent / "batch3.json")
    assert len(shipped["dirs"]) == len(set(shipped["dirs"])) == 19
    assert not {"skin29", "skin30", "skin45", "skin87", "skin88"} & set(shipped["dirs"])   # 第四批
