"""第四批（SEN-C-460）：各包自带着色器（顶点飘动、自发光贴图、星星、正反面不同底色）、水晶、粒子特效和不进仓库的付费素材。
着色器用拼出来的小 shadergraph（test_shader_effects.Sg），粒子用手写的最小预制体。"""
import hashlib
import json
from pathlib import Path

import convert
import fx_textures
import materials
import particles
from test_shader_effects import Sg, donut

ROOT = Path(__file__).resolve().parents[3]


def wpo_graph(sg: Sg, axes_a, axes_b=None, mask_ref=None):
    """顶点位置 = lerp(Position, Vector3 × sin(Position + 噪声(uv)) × _wpo_intensity + Position, 遮罩.R)。axes 是 Vector3 的
    哪几个分量接了飘动量；给了 axes_b 时是 lerp(a, b, _XY_Or_YZ)（DonutAvatar_WPO 一族）。"""
    pos = sg._node("PositionNode", [], ["Out"])
    noise = sg._node("SampleTexture2DLODNode", ["Texture", "UV", "LOD"], ["RGBA", "R", "G", "B", "A"])
    sine = sg._node("SineNode", ["In"], ["Out"])
    sg.link(sg.add(pos, "Out", noise, "RGBA"), "Out", sine, "In")
    amount = sg.mul(sine, "Out", sg.prop("_wpo_intensity"), "Out")

    def vec(axes):
        v = sg._node("Vector3Node", ["X", "Y", "Z"], ["Out"])
        for name, on in zip("XYZ", axes):
            if on:
                sg.link(amount, "Out", v, name)
        return v
    offset = vec(axes_a)
    if axes_b is not None:
        lerp = sg._node("LerpNode", ["A", "B", "T"], ["Out"])
        sg.link(offset, "Out", lerp, "A")
        sg.link(vec(axes_b), "Out", lerp, "B")
        sg.link(sg.prop("_XY_Or_YZ"), "Out", lerp, "T")
        offset = lerp
    mask = sg._node("SampleTexture2DLODNode", ["Texture", "UV", "LOD"], ["RGBA", "R", "G", "B", "A"])
    if mask_ref:
        sg.link(sg.prop(mask_ref, "Texture2D"), "Out", mask, "Texture")
    top = sg._node("LerpNode", ["A", "B", "T"], ["Out"])
    sg.link(pos, "Out", top, "A")
    sg.link(sg.add(offset, "Out", pos, "Out"), "Out", top, "B")
    sg.link(mask, "R", top, "T")
    sg.block("VertexDescription.Position", top, "Out")


def test_vertex_wobble_is_unsupported_without_fx_and_converted_with_it(tmp_path):
    sg = Sg()
    _, _, flat = donut(sg)
    sg.block("SurfaceDescription.Emission", flat, "Out")
    wpo_graph(sg, (0, 1, 1))
    g = materials.Graph(sg.write(tmp_path / "skin29_WPO.shadergraph"))
    assert any("顶点动画" in r for r in materials.godot_features(g)["unsupported"])   # 第一到三批照旧
    fx = {}
    f = materials.godot_features(g, fx)
    assert f["unsupported"] == []
    assert fx["wpo"] == {"axes": [[0.0, 1.0, 1.0], None], "xy": None, "intensity": "_wpo_intensity", "speed": "_Speed"}
    p = materials.fx_params(fx, {"floats": {"_wpo_intensity": 0.03, "_Speed": 0.25}, "colors": {}})
    assert p == {"floats": {"wpo_intensity": 0.03, "wpo_speed": 0.25}, "vectors": {"wpo_axis": [-0.0, 1.0, 1.0]},
                 "fx_textures": {"wpo_noise_tex": "noise", "wpo_mask_tex": "wpo_mask"}}
    # 强度是 0 的不加（也不找贴图）
    assert materials.fx_params(fx, {"floats": {"_wpo_intensity": 0.0}, "colors": {}}) == {}


def test_wobble_axis_blends_between_the_two_vectors_and_flips_x(tmp_path):
    sg = Sg(face=0)
    _, _, flat = donut(sg)
    sg.block("SurfaceDescription.Emission", flat, "Out")
    wpo_graph(sg, (1, 1, 0), (0, 1, 1), mask_ref="_WPOMask")
    fx = {}
    materials.godot_features(materials.Graph(sg.write(tmp_path / "DonutAvatar_WPOTwoSide.shadergraph")), fx)
    assert fx["wpo"]["axes"] == [[1.0, 1.0, 0.0], [0.0, 1.0, 1.0]] and fx["wpo"]["xy"] == "_XY_Or_YZ"
    p = materials.fx_params(fx, {"floats": {"_wpo_intensity": 0.5, "_XY_Or_YZ": 0.5, "_Speed": 0.35}, "colors": {}})
    assert p["vectors"]["wpo_axis"] == [-0.5, 1.0, 0.5]


def test_emissive_star_back_face_and_alpha_switch(tmp_path):
    """skin30 的自发光贴图、Skin45 的星星（底色和自发光都加）、TwoSideSignColor 的背面底色、_AlphaUseTexOrFloat。"""
    sg = Sg()
    base, _, flat = donut(sg)
    star = sg.mul(sg.mul(sg.prop("_StarColor", "Color"), "Out", sg._node("SampleTexture2DNode", ["UV"], ["A"]), "A"),
                  "Out", sg.prop("_StariIntensity"), "Out")
    back = sg.tex("_BaseColor_1")
    sg.block("SurfaceDescription.BaseColor", sg.add(sg.mul(base, "RGBA", sg.prop("_Kd"), "Out"), "Out", star, "Out"), "Out")
    emissive = sg.mul(sg.tex("_EmissiveTex"), "RGBA", sg.prop("_EmissiveIntensity"), "Out")
    sg.block("SurfaceDescription.Emission", sg.add(sg.add(flat, "Out", emissive, "Out"), "Out", star, "Out"), "Out")
    fx = {}
    f = materials.godot_features(materials.Graph(sg.write(tmp_path / "Skin45.shadergraph")), fx)
    assert f["unsupported"] == [] and fx["star"] and fx["emissive"] == {"strength": "_EmissiveIntensity"}
    p = materials.fx_params(fx, {"floats": {"_EmissiveIntensity": 2.0, "_StariIntensity": 1.0},
                                 "colors": {"_StarColor": [0.0, 2.0, 8.0, 1.0]}})
    assert p["floats"] == {"emission_tex_strength": 2.0, "star_strength": 1.0, "star_speed": 2.0}
    assert p["colors"] == {"star_color": [0.0, 2.0, 8.0, 1.0]}
    assert p["fx_textures"] == {"emission_tex": "emissive", "star_tex": "star", "star_dissolve_tex": "star_dissolve"}
    assert back   # _BaseColor_1 没接到输出：这里只看星星和自发光
    assert materials.fx_params({"back_tex": True, "alpha_switch": True},
                               {"floats": {"_AlphaUseTexOrFloat": 0.0, "_Alpha": 0.5}, "colors": {}}) == \
        {"floats": {"alpha_value": 0.5}, "flags": {"use_back_tex": True}, "fx_textures": {"back_tex": "back"}}


def test_crystal_params():
    p = materials.crystal_params({"floats": {"_CubeMapIntensity": 2.9, "_Smooth": 0.14, "_Metallic": 0.164,
                                             "_RefractAmount": 0.115, "_Kd": 1.0},
                                  "colors": {"_Color": [1.0, 1.0, 1.0, 0.0], "_FresnelColor": [0.5, 0.5, 0.5, 0.0]}})
    assert p == {"shader": "crystal", "floats": {"metallic_add": 0.164, "cube_intensity": 2.9, "refract_amount": 0.115,
                                                 "smooth_amount": 0.14},
                 "colors": {"tint": [1.0, 1.0, 1.0, 1.0], "fresnel_color": [0.5, 0.5, 0.5, 1.0]},
                 "fx_textures": {"orme_tex": "orme"}}


def test_particle_material_semantics_come_from_its_shader(tmp_path):
    """S_A_Tex_Add：叠加，颜色 × 强度 × 贴图 × 粒子颜色 × 粒子颜色；bubble：半透明，颜色不取贴图，透明度是贴图 R。"""
    sg = Sg(surface=1, face=0, lit=False)
    sg.objs[1]["m_AlphaMode"] = 2
    tex = sg.tex("_AlphaTex")
    vc1, vc2 = sg._node("VertexColorNode", [], ["Out"]), sg._node("VertexColorNode", [], ["Out"])
    col = sg.mul(sg.prop("_Color", "Color"), "Out", sg.prop("_Color_Intensity"), "Out")
    sg.block("SurfaceDescription.BaseColor", sg.mul(sg.mul(sg.mul(col, "Out", tex, "RGBA"), "Out", vc1, "Out"), "Out",
                                                    vc2, "Out"), "Out")
    sg.block("SurfaceDescription.Alpha", tex, "A")
    add = materials.particle_draw(materials.Graph(sg.write(tmp_path / "S_A_Tex_Add.shadergraph")))
    assert add == {"blend": "add", "color_from_texture": True, "alpha_from_red": False, "vertex_color_power": 2}
    sg = Sg(surface=1, lit=False)
    sg.block("SurfaceDescription.BaseColor", sg.mul(sg.prop("_Color", "Color"), "Out", sg.prop("_ColorIntensity"), "Out"),
             "Out")
    sg.block("SurfaceDescription.Alpha", sg.tex("_Tex"), "R")
    bubble = materials.particle_draw(materials.Graph(sg.write(tmp_path / "bubble.shadergraph")))
    assert bubble == {"blend": "mix", "color_from_texture": False, "alpha_from_red": True, "vertex_color_power": 0}


# ---- 粒子 ----

PREFAB = """%YAML 1.1
%TAG !u! tag:unity3d.com,2011:
--- !u!1 &100
GameObject:
  m_Name: PS_shizi (1)
--- !u!4 &101
Transform:
  m_GameObject: {fileID: 100}
  m_LocalRotation: {x: 0, y: 0, z: 0, w: 1}
  m_LocalPosition: {x: 0.5, y: 1, z: 0.25}
  m_LocalScale: {x: 2, y: 2, z: 2}
  m_Father: {fileID: 0}
--- !u!198 &102
ParticleSystem:
  m_GameObject: {fileID: 100}
  lengthInSec: 5
  looping: 1
  prewarm: 1
  moveWithTransform: 1
  scalingMode: 0
  InitialModule:
    startLifetime: {minMaxState: 3, scalar: 2, minScalar: 1}
    startSpeed: {minMaxState: 0, scalar: 0.5, minScalar: 0.5}
    startSize: {minMaxState: 3, scalar: 0.04, minScalar: 0.02}
    startRotation: {minMaxState: 0, scalar: 0, minScalar: 0}
    startColor:
      minMaxState: 0
      maxColor: {r: 1, g: 0.5, b: 0, a: 1}
    gravityModifier: {minMaxState: 0, scalar: 0, minScalar: 0}
    maxNumParticles: 1000
  ShapeModule:
    enabled: 1
    type: 4
    angle: 25
    radius: {value: 0.35}
    radiusThickness: 1
  EmissionModule:
    enabled: 1
    rateOverTime: {minMaxState: 0, scalar: 3, minScalar: 3}
    m_Bursts: []
  ColorModule:
    enabled: 1
    gradient:
      minMaxState: 1
      maxGradient:
        key0: {r: 1, g: 1, b: 1, a: 0}
        key1: {r: 1, g: 0.2, b: 0, a: 1}
        key2: {r: 0, g: 0, b: 0, a: 0}
        ctime0: 0
        ctime1: 65535
        atime0: 0
        atime1: 32768
        atime2: 65535
        m_NumColorKeys: 2
        m_NumAlphaKeys: 3
  TrailModule:
    enabled: 1
--- !u!199 &103
ParticleSystemRenderer:
  m_GameObject: {fileID: 100}
  m_RenderMode: 0
  m_Materials:
  - {fileID: 2100000, guid: 27dc6d0b000000000000000000000000, type: 2}
"""


def test_particle_system_becomes_a_godot_emitter(tmp_path):
    p = tmp_path / "PS.prefab"
    p.write_text(PREFAB, encoding="utf-8")
    assert particles.has_particles(p)
    fx = particles.convert(p, {"PS_shizi": {"texture": "Assets/x/T_shizi.png", "blend": "add", "intensity": 3.0}})
    (e,) = fx["emitters"]
    assert e["name"] == "PS_shizi (1)" and e["origin"] == [-0.5, 1.0, 0.25]
    assert e["local_coords"] is False   # moveWithTransform 1 = 世界空间
    assert (e["amount"], e["lifetime"], e["lifetime_randomness"], e["preprocess"]) == (6, 2.0, 0.5, 2.0)
    pr = e["process"]
    assert pr["scale"] == [0.04, 0.08]   # 整条层级缩放 2
    assert pr["emission_shape"] == "ring" and pr["emission_ring_radius"] == 0.7 and pr["spread"] == 25.0
    assert pr["initial_velocity"] == [1.0, 1.0] and pr["color_start"] == {"color": [1.0, 0.5, 0.0, 1.0]}
    assert pr["color_ramp"][0] == [0.0, 1.0, 1.0, 1.0, 0.0] and pr["color_ramp"][1][4] == 1.0
    assert e["draw"] == {"facing": "billboard", "texture": "Assets/x/T_shizi.png", "blend": "add", "intensity": 3.0}
    assert "拖尾模块不做" in e["notes"]
    # 材质编号比名字优先；什么都没指定时用自制柔光点
    by_guid = particles.convert(p, {"guid:27dc6d0b000000000000000000000000": {"blend": "mix"}, "PS_shizi": {}})
    assert by_guid["emitters"][0]["draw"]["blend"] == "mix"
    assert particles.convert(p)["emitters"][0]["draw"]["texture"] == particles.FX_DOT


def test_curves_and_gradients():
    c = {"minMaxState": 1, "scalar": 2.0, "maxCurve": {"m_Curve": [{"time": 0, "value": 0, "inSlope": 1, "outSlope": 1},
                                                                    {"time": 1, "value": 1, "inSlope": 1, "outSlope": 1}]}}
    assert particles.min_max(c) == (0.0, 2.0)
    assert particles.over_life(c, samples=2) == [[0.0, 0.0], [0.5, 1.0], [1.0, 2.0]]
    assert particles.over_life({"minMaxState": 0, "scalar": 1}) is None


# ---- 付费素材不进仓库 ----

def test_private_files_stay_out_of_the_repository(tmp_path):
    repo, private = tmp_path / "repo", tmp_path / "private"
    src = tmp_path / "snap/Assets/_Gensen/Characters/AvatarPaks/skin30/art/cfxr bubble.png"
    src.parent.mkdir(parents=True)
    fx_textures.png(src, 8, 8, [[255, 0, 0] * 8] * 8)
    report = convert.parts_mod.Report()
    pf = convert.PrivateFiles({"dirs": ["skin30"], "patterns": ["^cfxr "], "reason": "Q-684"}, repo, private, report)
    rel_char = Path("AvatarPaks/skin30/art/cfxr bubble.png")
    assert pf.matches(rel_char) and not pf.matches(Path("AvatarPaks/skin30/art/T_hudie.png"))
    assert not pf.matches(Path("AvatarPaks/skin29/art/cfxr bubble.png"))
    res = pf.stage(src, Path("assets/avatar/packs/skin30/source") / rel_char, Path("Assets/_Gensen/Characters") / rel_char)
    digest = hashlib.sha256(src.read_bytes()).hexdigest()
    rel = f"assets/avatar/packs/skin30/source/AvatarPaks/skin30/art/private_{digest[:8]}.png"
    assert res == "res://" + rel
    assert (private / rel).read_bytes() == src.read_bytes()                       # 原文件在仓库外
    assert hashlib.sha256((repo / rel).read_bytes()).hexdigest() != digest        # 仓库里是占位图
    assert not list(repo.rglob("cfxr*"))
    pf.write()
    manifest_text = (repo / convert.PRIVATE_MANIFEST).read_text(encoding="utf-8")
    entry = json.loads(manifest_text)["files"][rel]
    assert entry == {"sha256": digest, "bytes": len(src.read_bytes()), "pack": "skin30"} and report.errors == []
    assert "cfxr" not in manifest_text                                            # 清单不记原文件名（SEN-C-461）
    # 没给 --private-dir：记错误（这一包出不了正式包）
    pf2 = convert.PrivateFiles({"dirs": ["skin30"], "patterns": ["^cfxr "]}, repo, None, report)
    pf2.stage(src, Path("assets/avatar/packs/skin30/source") / rel_char, rel_char)
    assert any("--private-dir" in e for e in report.errors)
    assert not any("cfxr" in e for e in report.errors)


def test_private_tga_gets_a_tga_placeholder(tmp_path):
    """T_FX_Tile_ 一族是 .TGA（SEN-C-461）：占位图照原扩展名做成 tga，Godot 照常能导入。"""
    repo, private = tmp_path / "repo", tmp_path / "private"
    src = tmp_path / "snap/Assets/_Gensen/Characters/AvatarPaks/skin30/art/T_FX_Tile_0032.TGA"
    src.parent.mkdir(parents=True)
    src.write_bytes(b"licensed tga bytes")
    report = convert.parts_mod.Report()
    pf = convert.PrivateFiles({"dirs": ["skin30"], "patterns": ["^T_FX_Tile_"]}, repo, private, report)
    rel_char = Path("AvatarPaks/skin30/art/T_FX_Tile_0032.TGA")
    res = pf.stage(src, Path("assets/avatar/packs/skin30/source") / rel_char, Path("Assets/_Gensen/Characters") / rel_char)
    digest = hashlib.sha256(src.read_bytes()).hexdigest()
    rel = f"assets/avatar/packs/skin30/source/AvatarPaks/skin30/art/private_{digest[:8]}.tga"
    assert res == "res://" + rel and report.errors == []
    head = (repo / rel).read_bytes()[:18]
    assert head[2] == 2 and int.from_bytes(head[12:14], "little") == 64 and head[16] == 32   # 不压缩 64×64 BGRA
    assert len((repo / rel).read_bytes()) == 18 + 64 * 64 * 4
    assert (private / rel).read_bytes() == src.read_bytes()
    assert not list(repo.rglob("T_FX_Tile*"))


def test_private_dir_must_be_outside_any_repository(tmp_path):
    """--private-dir 和出包脚本一样核对（SEN-C-461）：绝对路径、已存在、不在仓库里，也不在要写的工程里。"""
    proj = tmp_path / "proj"
    (proj / "inner").mkdir(parents=True)
    outside = tmp_path / "private"
    outside.mkdir()
    assert convert.private_dir_problem(str(outside), proj) is None
    assert convert.private_dir_problem("private", proj) == "要写绝对路径"
    assert convert.private_dir_problem(str(tmp_path / "missing"), proj) == "目录不存在"
    assert convert.private_dir_problem(str(proj / "inner"), proj) == "在要写的工程里"
    assert convert.private_dir_problem(str(ROOT / "tools"), tmp_path / "elsewhere") == "在 Git 仓库里"


def test_samples_refuse_private_files(tmp_path):
    """旧的样例转换（samples.json）不拷付费素材，记错误（SEN-C-461）。"""
    unity = tmp_path / "snap"
    paid = unity / "Assets/_Gensen/Characters/AvatarPaks/skin30/art/cfxr bubble.png"
    own = unity / "Assets/_Gensen/Characters/AvatarPaks/skin30/art/T_hudie.png"
    paid.parent.mkdir(parents=True)
    report = convert.parts_mod.Report()
    pf = convert.PrivateFiles({"dirs": ["skin30"], "patterns": ["^cfxr "]}, tmp_path / "repo", None, report)
    assert pf.matches_source(paid, unity) and not pf.matches_source(own, unity)
    assert not pf.matches_source(tmp_path / "elsewhere/cfxr bubble.png", unity)


def test_generated_textures_match_the_committed_files(tmp_path):
    out = tmp_path / "modules/avatar/shaders"
    out.mkdir(parents=True)
    fx_textures.main(tmp_path)
    for name in ("crystal_env.png", "wpo_noise.png", "fx_dot.png"):
        assert (out / name).read_bytes() == (ROOT / "modules/avatar/shaders" / name).read_bytes(), name


def test_batch4_file():
    spec = json.loads((ROOT / "tools/unity_export/batch4.json").read_text(encoding="utf-8"))
    assert spec["fx"] is True
    assert spec["dirs"] == ["skin29", "skin30", "skin45", "skin46", "skin67", "skin68", "skin87", "skin88"]
    earlier = set()
    for n in (1, 2, 3):
        b = json.loads((ROOT / f"tools/unity_export/batch{n}.json").read_text(encoding="utf-8"))
        assert "fx" not in b   # 前三批不开第四批的转换，结果和以前一样
        earlier |= set(b["dirs"])
    assert not earlier & set(spec["dirs"])
