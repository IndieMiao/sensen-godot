"""着色器效果（materials.py，SEN-C-454）：用拼出来的小 shadergraph 和材质核对认法和换算。"""
import json
from pathlib import Path

import materials

CHAR = "Assets/_Gensen/Characters"


class Sg:
    """拼一个最小的 .shadergraph：属性、属性节点、贴图取样、乘法、菲涅尔、输出块，和 Unity 存的结构一样
    （对象之间空一行，节点的槽是单独的对象，连线按节点编号和槽号）。"""

    def __init__(self, surface=0, face=2, clip=False, lit=True):
        self.objs, self.edges, self.n = [], [], 0
        sub = self._obj("UnityEditor.Rendering.Universal.ShaderGraph." +
                        ("UniversalLitSubTarget" if lit else "UniversalUnlitSubTarget"))
        self._obj("UnityEditor.Rendering.Universal.ShaderGraph.UniversalTarget", m_ActiveSubTarget={"m_Id": sub},
                  m_SurfaceType=surface, m_RenderFace=face, m_AlphaClip=clip, m_CastShadows=True)
        self.props = {}

    def _obj(self, kind, **kw):
        self.n += 1
        oid = f"o{self.n}"
        self.objs.append({"m_Type": kind, "m_ObjectId": oid, **kw})
        return oid

    def _node(self, kind, ins, outs, **kw):
        slots, ids = [], {}
        for k, name in enumerate(ins + outs):
            sid = self._obj("UnityEditor.ShaderGraph.Vector1MaterialSlot", m_Id=k, m_DisplayName=name,
                            m_SlotType=0 if k < len(ins) else 1)
            slots.append({"m_Id": sid})
            ids[name] = k
        return self._obj(f"UnityEditor.ShaderGraph.{kind}", m_Slots=slots, **kw), ids

    def link(self, src, out, dst, inp):
        self.edges.append({"m_OutputSlot": {"m_Node": {"m_Id": src[0]}, "m_SlotId": src[1][out]},
                           "m_InputSlot": {"m_Node": {"m_Id": dst[0]}, "m_SlotId": dst[1][inp]}})

    def prop(self, ref, kind="Vector1"):
        if ref not in self.props:
            self.props[ref] = self._obj(f"UnityEditor.ShaderGraph.Internal.{kind}ShaderProperty",
                                        m_DefaultReferenceName=ref, m_OverrideReferenceName="")
        return self._node("PropertyNode", [], ["Out"], m_Property={"m_Id": self.props[ref]})

    def tex(self, ref):
        node = self._node("SampleTexture2DNode", ["Texture", "UV"], ["RGBA", "R", "G", "B", "A"])
        self.link(self.prop(ref, "Texture2D"), "Out", node, "Texture")
        return node

    def mul(self, a, a_out, b, b_out):
        node = self._node("MultiplyNode", ["A", "B"], ["Out"])
        self.link(a, a_out, node, "A")
        self.link(b, b_out, node, "B")
        return node

    def add(self, a, a_out, b, b_out):
        node = self._node("AddNode", ["A", "B"], ["Out"])
        self.link(a, a_out, node, "A")
        self.link(b, b_out, node, "B")
        return node

    def fresnel(self, power_ref=None):
        node = self._node("FresnelNode", ["Normal", "View Dir", "Power"], ["Out"])
        if power_ref:
            self.link(self.prop(power_ref), "Out", node, "Power")
        return node

    def block(self, name, src, out):
        node = self._node("BlockNode", ["In"], [], m_SerializedDescriptor=name)
        self.link(src, out, node, "In")

    def write(self, path: Path):
        self._obj("UnityEditor.ShaderGraph.GraphData", m_Edges=self.edges)
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("\n\n".join(json.dumps(o, indent=4) for o in self.objs), encoding="utf-8")
        return path


def donut(sg: Sg):
    """主着色器那几根线：底色 = 贴图 × _Kd；光滑度 = _Ksmooth；自发光 = 贴图 × _Ke × lerp(_AO.R)。"""
    base = sg.tex("_BaseColor")
    sg.block("SurfaceDescription.BaseColor", sg.mul(base, "RGBA", sg.prop("_Kd"), "Out"), "Out")
    sg.block("SurfaceDescription.Smoothness", sg.prop("_Ksmooth"), "Out")
    ao = sg.tex("_AO")
    flat = sg.mul(sg.mul(base, "RGBA", sg.prop("_Ke"), "Out"), "Out", ao, "R")
    return base, ao, flat


MAT = """%YAML 1.1
%TAG !u! tag:yousandi.cn,2023:
--- !u!21 &2100000
Material:
  m_Name: {name}
  m_Shader: {{fileID: -6465566751694194690, guid: {guid}, type: 3}}
  m_SavedProperties:
    m_TexEnvs:
    - _AO:
        m_Texture: {{fileID: 0}}
    - _BaseColor:
        m_Texture: {{fileID: 0}}
    m_Floats:{floats}
    m_Colors:{colors}
"""


def mat(path: Path, guid: str, floats: dict, colors: dict = None) -> Path:
    path.parent.mkdir(parents=True, exist_ok=True)
    fl = "".join(f"\n    - {k}: {v}" for k, v in floats.items()) or " []"
    co = "".join(f"\n    - {k}: {{r: {c[0]}, g: {c[1]}, b: {c[2]}, a: 1}}" for k, c in (colors or {}).items()) or " []"
    path.write_text(MAT.format(name=path.stem, guid=guid, floats=fl, colors=co), encoding="utf-8")
    return path


def groups(tmp: Path, entries: dict) -> Path:
    d = tmp / "groups"
    d.mkdir()
    body = "".join(f"  - m_GUID: {g}\n    m_Address: {a}\n" for g, a in entries.items())
    (d / "Shaders.asset").write_text("--- !u!114 &1\nMonoBehaviour:\n  m_SerializeEntries:\n" + body, encoding="utf-8")
    return d


# ---- 着色器读法 ----

def test_main_shader_needs_nothing_extra(tmp_path):
    sg = Sg()
    _, _, flat = donut(sg)
    sg.block("SurfaceDescription.Emission", flat, "Out")
    f = materials.godot_features(materials.Graph(sg.write(tmp_path / "DonutAvatar.shadergraph")))
    assert f["blend"] == "opaque" and not f["double_sided"] and not f["unsupported"]
    assert materials.material_params(f, {"floats": {"_Kd": 1.0}, "colors": {}}) == {}


def test_transparent_two_sided_and_clip_come_from_the_target(tmp_path):
    for surface, face, clip, blend, double in ((1, 0, False, "alpha", True), (0, 2, True, "clip", False),
                                               (0, 0, False, "opaque", True)):
        sg = Sg(surface=surface, face=face, clip=clip)
        base, _, flat = donut(sg)
        sg.block("SurfaceDescription.Alpha", base, "A")
        sg.block("SurfaceDescription.Emission", sg.mul(flat, "Out", base, "A") if surface else flat, "Out")
        f = materials.godot_features(materials.Graph(sg.write(tmp_path / f"g{surface}{face}{clip}.shadergraph")))
        assert (f["blend"], f["double_sided"], f["unsupported"]) == (blend, double, [])


def test_rim_colour_and_orme_mask(tmp_path):
    """DonutAvatar_FresnelColorMaskORME：自发光 += 菲涅尔^_FresnelPower × _FresnelColor + _AO.A × _FresnelColor ×
    _MaskEmissiveIntensity。"""
    sg = Sg(clip=True)
    base, ao, flat = donut(sg)
    color = sg.prop("_FresnelColor", "Color")
    rim = sg.mul(sg.fresnel("_FresnelPower"), "Out", color, "Out")
    mask = sg.mul(sg.mul(ao, "A", color, "Out"), "Out", sg.prop("_MaskEmissiveIntensity"), "Out")
    sg.block("SurfaceDescription.Emission", sg.add(sg.add(flat, "Out", rim, "Out"), "Out", mask, "Out"), "Out")
    sg.block("SurfaceDescription.Alpha", base, "A")
    f = materials.godot_features(materials.Graph(sg.write(tmp_path / "orme.shadergraph")))
    assert f["unsupported"] == []
    assert f["rim"] == [{"color": "_FresnelColor", "power": "_FresnelPower", "scale": []}]
    assert f["mask_emission"] == "_MaskEmissiveIntensity"
    p = materials.material_params(f, {"floats": {"_FresnelPower": 2.25, "_MaskEmissiveIntensity": 0.5},
                                      "colors": {"_FresnelColor": [1.1, 2.35, 1.9, 1.0]}})
    assert p == {"blend": "clip", "colors": {"rim_color": [1.1, 2.35, 1.9, 1.0]},
                 "floats": {"rim_power": 2.25, "mask_emission": 0.5}, "needs_orm": True}


def test_texture_rim_keeps_its_multipliers(tmp_path):
    """skin09：自发光 += 底色 × _Kd × 菲涅尔^_FresnelPower × _FresnelIntensity。"""
    sg = Sg()
    base, _, flat = donut(sg)
    tinted = sg.mul(base, "RGBA", sg.prop("_Kd"), "Out")
    rim = sg.mul(sg.mul(tinted, "Out", sg.fresnel("_FresnelPower"), "Out"), "Out", sg.prop("_FresnelIntensity"), "Out")
    sg.block("SurfaceDescription.Emission", sg.add(flat, "Out", rim, "Out"), "Out")
    f = materials.godot_features(materials.Graph(sg.write(tmp_path / "skin09.shadergraph")))
    assert f["rim"] == [{"color": None, "power": "_FresnelPower", "scale": ["_FresnelIntensity", "_Kd"]}]
    p = materials.material_params(f, {"floats": {"_FresnelPower": 1.0, "_FresnelIntensity": 0.4, "_Kd": 1.0},
                                      "colors": {}})
    assert p == {"floats": {"rim_power": 1.0, "rim_tex_strength": 0.4}}


def test_orm_channels(tmp_path):
    """DonutAvatar_ORM：遮蔽 = R × _KAo，金属 = B × _KMetallic，光滑 = _Ksmooth × (1 - G)。"""
    sg = Sg()
    base = sg.tex("_BaseColor")
    ao = sg.tex("_AO")
    sg.block("SurfaceDescription.BaseColor", sg.mul(base, "RGBA", sg.prop("_Kd"), "Out"), "Out")
    sg.block("SurfaceDescription.Occlusion", sg.mul(ao, "R", sg.prop("_KAo"), "Out"), "Out")
    sg.block("SurfaceDescription.Metallic", sg.mul(ao, "B", sg.prop("_KMetallic"), "Out"), "Out")
    sg.block("SurfaceDescription.Smoothness", sg.mul(sg.prop("_Ksmooth"), "Out", ao, "G"), "Out")
    f = materials.godot_features(materials.Graph(sg.write(tmp_path / "orm.shadergraph")))
    assert (f["metallic"], f["metallic_scale"], f["roughness_tex"], f["occlusion"]) == ("tex", "_KMetallic", True, "_KAo")
    p = materials.material_params(f, {"floats": {"_KAo": 1.0, "_KMetallic": 1.0}, "colors": {}})
    # ao_strength 0：遮蔽只算 ORM 的 R × _KAo 一道，不再和主着色器的 _Kao 那道相乘（SEN-C-455#6）
    assert p == {"floats": {"metallic": 1.0, "occlusion_strength": 1.0, "ao_strength": 0.0},
                 "flags": {"metallic_from_tex": True, "roughness_from_tex": True}, "needs_orm": True}


def test_what_godot_cannot_do_is_named(tmp_path):
    sg = Sg(lit=False)
    donut(sg)
    pos = sg._node("PositionNode", [], ["Out"])
    sg.block("VertexDescription.Position", sg.mul(pos, "Out", sg.prop("_wpo_intensity"), "Out"), "Out")
    second = sg.tex("_BaseColor_1")
    sg.block("SurfaceDescription.Emission", second, "RGBA")
    f = materials.godot_features(materials.Graph(sg.write(tmp_path / "wpo.shadergraph")))
    text = "；".join(f["unsupported"])
    assert "无光照" in text and "顶点动画（_wpo_intensity）" in text and "_BaseColor_1.RGBA" in text


# ---- 着色器编号 → 文件，材质结果 ----

def snapshot(tmp: Path):
    char = tmp / CHAR
    sg = Sg(surface=1)
    base, _, flat = donut(sg)
    sg.block("SurfaceDescription.Alpha", base, "A")
    sg.block("SurfaceDescription.Emission", sg.mul(flat, "Out", base, "A"), "Out")
    sg.write(char / "Materials/DonutAvatar_Alpha.shadergraph")
    # 两个参数一样、只差正反面和镂空的着色器，Addressables 组里都没有。
    for name, face, clip in (("FresnelColor", 2, False), ("FresnelColorMaskTwoSide", 0, True)):
        sg = Sg(face=face, clip=clip)
        base, _, flat = donut(sg)
        rim = sg.mul(sg.fresnel("_FresnelPower"), "Out", sg.prop("_FresnelColor", "Color"), "Out")
        sg.block("SurfaceDescription.Emission", sg.add(flat, "Out", rim, "Out"), "Out")
        sg.block("SurfaceDescription.Alpha", base, "A")
        sg.write(char / f"Materials/DonutAvatar_{name}.shadergraph")
    return char


def test_shader_found_in_addressables(tmp_path):
    char = snapshot(tmp_path)
    m = mat(char / "AvatarPaks/glass/M_glass1.mat", "a" * 32, {"_Kd": 1, "_Ksmooth": 0.1})
    idx = materials.ShaderIndex(tmp_path, [groups(tmp_path, {"a" * 32: f"{CHAR}/Materials/DonutAvatar_Alpha.shadergraph"})])
    c = materials.classify(idx, m)
    assert (c["shader"], c["how"], c["status"], c["params"]) == ("DonutAvatar_Alpha", "addressables", "ok", {"blend": "alpha"})
    assert c["floats"] == {"diffuse_strength": 1.0, "smoothness": 0.1}


def test_fingerprint_ties_take_the_widest_render_mode(tmp_path):
    char = snapshot(tmp_path)
    props = {"_Kd": 1, "_Ke": 0.3, "_Ksmooth": 0.1, "_FresnelPower": 2.25}
    m = mat(char / "AvatarPaks/skin90/M_skin90_hair.mat", "b" * 32, props, {"_FresnelColor": (0.8, 1.5, 1.0)})
    mat(char / "AvatarPaks/skin90/M_skin90_shoes.mat", "b" * 32, props, {"_FresnelColor": (1, 1, 1)})
    c = materials.classify(materials.ShaderIndex(tmp_path), m)
    assert c["how"] == "fingerprint" and c["status"] == "approx"
    assert c["shader"] == "DonutAvatar_FresnelColor / DonutAvatar_FresnelColorMaskTwoSide"
    assert c["params"] == {"blend": "clip", "double_sided": True, "colors": {"rim_color": [0.8, 1.5, 1.0, 1.0]},
                           "floats": {"rim_power": 2.25}}


def test_shader_missing_from_snapshot_is_unsupported(tmp_path):
    char = snapshot(tmp_path)
    props = {"_Kd": 1, "_Ke": 0.3, "_Ksmooth": 0.1, "_FresnelPower": 1, "_AlphaUseTexOrFloat": 1}
    m = mat(char / "AvatarPaks/skin73/M_skin73_mask.mat", "c" * 32, props, {"_FresnelColor": (1, 1, 1)})
    c = materials.classify(materials.ShaderIndex(tmp_path), m)
    assert c["status"] == "unsupported" and c["params"] == {}
    assert "_AlphaUseTexOrFloat" in c["notes"][0]
