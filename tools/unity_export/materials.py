"""从 Unity .mat 提取 float 参数并映射到 toon shader 参数名。贴图靠 convention 定位，不走 .mat 引用。

SEN-C-454 起，整批转换（batch.py）还要知道材质用的是哪个着色器、那个着色器做了什么：
- 着色器编号 → 文件：快照里 .meta 加密，但 Addressables 的 Shaders 组记着编号和路径（SEN-C-428 的只读副本）；
  组里没有的，按材质里存的参数名在快照的 shadergraph 里比对（fingerprint），比对不唯一就如实报告。
- 着色器做了什么：直接读 shadergraph（JSON）：表面类型（不透明/透明）、正反面、镂空、有没有光照，
  再顺着连线看每个输出（底色、光滑度、金属度、遮蔽、透明度、自发光、顶点位置）用到了哪些参数和贴图通道。
  Godot 的 avatar_toon 系列能做的：透明、双面、镂空、彩色边光（_FresnelColor）、贴图色边光、
  ORM 贴图（R 遮蔽、G 粗糙、B 金属）、ORME 的 A 通道发光遮罩、常数金属度。超出这些的（顶点动画、
  水晶/镭射的自定义函数和立方体贴图、双面不同贴图、无光照等）记成“转不了”和原因，材质按主着色器的参数转。
"""
import json
import re
from collections import Counter
from pathlib import Path

import unity_yaml

# 映射按 Unity DonutAvatar.shadergraph 的真实语义（URP Lit 表面输出）对齐。
# 2026-09-01 修正：_Ksmooth 是 Smoothness 而非 ramp 宽度，此前完全没映射，
# 于是 Godot 侧高光被写死掐掉；_Kshadow 是 graph 内部 Lerp 系数、不对应任何
# Godot 表面输入，硬映射成"暗部亮度"是画面变平的主因之一，故不再映射。
FLOAT_MAP = {"_Kao": "ao_strength", "_Ksmooth": "smoothness",
             "_Kd": "diffuse_strength", "_Ke": "emission_strength",
             "_FresnelHighLight": "rim_strength"}

def extract_floats(mat_path) -> dict:
    docs = unity_yaml.load_documents(mat_path)
    for doc in docs:
        mat = doc.get("Material")
        if not mat:
            continue
        floats = {}
        saved = mat.get("m_SavedProperties", {}) or {}
        for item in saved.get("m_Floats", []) or []:
            if isinstance(item, dict):
                for k, v in item.items():
                    if k in FLOAT_MAP and v is not None:
                        floats[FLOAT_MAP[k]] = float(v)
        return floats
    return {}

# 美术侧命名漂移：材质文件名里的槽位词与 partType 解析出的 slot_word 常常不一致。
# 实测样本：hairHat 的材质叫 M_hair20 / M_skin88_hair；eyes 的叫 M_baseboy_eye；
# messengerBag 的叫 M_skin47_messagebag（美术把 messenger 写成了 message）。
# 按"最具体优先"依次尝试，第一个有命中的别名即停——避免 hair 这种宽别名
# 抢在 hairHat 之前误命中同目录下别的部件材质。
SLOT_WORD_ALIASES = {
    "hairHat": ("hairHat", "hairhat", "hair"),
    "eyes": ("eyes", "eye"),
    "messengerBag": ("messengerBag", "messengerbag", "messagebag"),
}

def find_material_files(folder, slot_word):
    """M_*<slot_word>*.mat（大小写不敏感），返回全部命中（已排序），无则 []。
    slot_word 找不到时按 SLOT_WORD_ALIASES 依次退让。"""
    if folder is None or not folder.is_dir():
        return []
    names = sorted(folder.iterdir())
    for word in SLOT_WORD_ALIASES.get(slot_word, (slot_word,)):
        pat = re.compile(rf"^M_.*{re.escape(word)}.*\.mat$", re.I)
        hits = [p for p in names if pat.match(p.name)]
        if hits:
            return hits
    return []

def find_material_file(folder, slot_word):
    """M_*<slot_word>*.mat（大小写不敏感），无则 None。find_material_files 的首个命中。"""
    hits = find_material_files(folder, slot_word)
    return hits[0] if hits else None


# ---- 材质文件 ----

def read_material(mat_path) -> dict:
    """.mat 里的着色器编号和存下的参数：{"shader": guid 或 "", "floats": {名: 值}, "colors": {名: [r,g,b,a]},
    "props": 存过的全部参数名}。读不出时返回空的同形字典。"""
    out = {"shader": "", "floats": {}, "colors": {}, "props": set()}
    for doc in unity_yaml.load_documents(mat_path):
        mat = doc.get("Material")
        if not mat:
            continue
        out["shader"] = str((mat.get("m_Shader") or {}).get("guid") or "")
        saved = mat.get("m_SavedProperties", {}) or {}
        for key in ("m_TexEnvs", "m_Ints", "m_Floats", "m_Colors"):
            for item in saved.get(key, []) or []:
                if not isinstance(item, dict):
                    continue
                for k, v in item.items():
                    out["props"].add(str(k))
                    if key == "m_Floats" and v is not None:
                        out["floats"][str(k)] = float(v)
                    elif key == "m_Colors" and isinstance(v, dict):
                        out["colors"][str(k)] = [float(v.get(c, 0.0)) for c in "rgba"]
        return out
    return out


# ---- shadergraph ----

# 节点里直接选的贴图在材质里存成的参数名（Graph.embedded）。
_EMBEDDED = re.compile(r"^_Sample\w+_[0-9a-f]{32}_\w+_\d+_(Texture2D|Cubemap)$")
# 和着色器效果无关、Unity 自己往材质里存的参数。
_UNITY_PROPS = {"unity_Lightmaps", "unity_LightmapsInd", "unity_ShadowMasks", "_QueueControl", "_QueueOffset"}
# 连线上这些节点本身就说明了用途，记进来源里（其余节点只是运算，往上追它的输入）。
_NOTABLE_NODES = {"Time", "Position", "CustomFunction", "SampleCubemap", "SampleTexture2DLOD", "NormalVector",
                  "ViewDirection", "Fresnel", "ScreenPosition", "SceneColor", "SceneDepth"}


class Graph:
    """一个 .shadergraph 的设置和连线。sources(块名) 是这个输出用到的参数、贴图通道（如 "_AO.B"）和
    特殊节点（如 "Time"）；fresnel_terms() 是自发光里每一项菲涅尔：(指数的来源, 乘上去的因子)。"""

    def __init__(self, path: Path, rel: str = ""):
        self.path = Path(path)
        self.rel = rel or self.path.name
        self.name = self.path.stem
        text = self.path.read_text(encoding="utf-8-sig", errors="replace")
        objs = [json.loads(chunk) for chunk in re.split(r"\n\s*\n(?=\{)", text) if chunk.strip()]
        self._by_id = {o["m_ObjectId"]: o for o in objs if "m_ObjectId" in o}
        kind = lambda o: str(o.get("m_Type", "")).rsplit(".", 1)[-1]
        self.props = {}
        self.lit = None
        target = {}
        for o in objs:
            k = kind(o)
            if k.endswith("ShaderProperty"):
                ref = o.get("m_OverrideReferenceName") or o.get("m_DefaultReferenceName") or ""
                self.props[ref] = k[:-len("ShaderProperty")]
            elif k == "UniversalTarget":
                target = o
            elif k.endswith("SubTarget"):
                self.lit = {"UniversalLitSubTarget": True, "UniversalUnlitSubTarget": False}.get(k)
        self.transparent = target.get("m_SurfaceType") == 1
        self.two_sided = target.get("m_RenderFace") == 0   # URP RenderFace：0 双面、1 背面、2 正面
        self.alpha_clip = bool(target.get("m_AlphaClip"))
        self.alpha_mode = int(target.get("m_AlphaMode", 0))   # URP：0 透明混合、1 预乘、2 叠加、3 相乘
        self.cast_shadows = bool(target.get("m_CastShadows", True))
        graph = next((o for o in objs if kind(o) == "GraphData"), {})
        self._in = {}    # (节点, 输入槽) → (节点, 输出槽)
        self._out = {}   # (节点, 输出槽) → [(节点, 输入槽)]
        for e in graph.get("m_Edges", []):
            o, i = e["m_OutputSlot"], e["m_InputSlot"]
            src, dst = (o["m_Node"]["m_Id"], o["m_SlotId"]), (i["m_Node"]["m_Id"], i["m_SlotId"])
            self._in[dst] = src
            self._out.setdefault(src, []).append(dst)
        self.blocks = {str(o.get("m_SerializedDescriptor", "")): o["m_ObjectId"] for o in objs if kind(o) == "BlockNode"}
        self._kind = kind
        self._memo = {}
        # 节点里直接选的贴图（没接属性）：Unity 给材质存成 _<节点类型>_<节点编号>_<槽名>_<槽号>_<类型> 这样的参数
        # （_SampleTexture2D_8f74…_Texture_1_Texture2D）。SEN-C-460 起比对着色器时算作这个着色器的参数。
        self.embedded = set()
        for o in objs:
            k = kind(o).removesuffix("Node")
            if not k.startswith(("SampleTexture2D", "SampleCubemap", "SampleRawCubemap", "SampleReflectedCubemap")):
                continue
            for slot in self._slots(o):
                t = self._kind(slot)
                if slot.get("m_SlotType") == 0 and t.endswith("InputMaterialSlot") and \
                        ("Texture2D" in t or "Cubemap" in t) and (o["m_ObjectId"], slot["m_Id"]) not in self._in:
                    typ = "Cubemap" if "Cubemap" in t else "Texture2D"
                    self.embedded.add(f"_{k}_{o['m_ObjectId']}_{slot.get('m_DisplayName')}_{slot['m_Id']}_{typ}")

    def upstream(self, nid) -> set:
        """节点往上游连到的所有节点（含自己）。"""
        seen, stack = set(), [nid]
        while stack:
            n = stack.pop()
            if n in seen:
                continue
            seen.add(n)
            for s in self._slots(self._by_id[n]):
                if s.get("m_SlotType") == 0 and (n, s["m_Id"]) in self._in:
                    stack.append(self._in[(n, s["m_Id"])][0])
        return seen

    def input_node(self, nid, name: str):
        """节点名为 name 的输入槽接的上游节点，没接时 None。"""
        for s in self._slots(self._by_id[nid]):
            if s.get("m_SlotType") == 0 and s.get("m_DisplayName") == name and (nid, s["m_Id"]) in self._in:
                return self._in[(nid, s["m_Id"])][0]
        return None

    def vector3(self, nid) -> list:
        """Vector3 节点三个分量：接了连线的记 1（乘的是同一个飘动量），没接的取槽里的值。"""
        out = []
        for c in "XYZ":
            s = next((s for s in self._slots(self._by_id[nid])
                      if s.get("m_DisplayName") == c and s.get("m_SlotType") == 0), None)
            if s is None:
                out.append(0.0)
            elif (nid, s["m_Id"]) in self._in:
                out.append(1.0)
            else:
                v = s.get("m_Value", 0.0)
                out.append(float(v) if isinstance(v, (int, float)) else 0.0)
        return out

    def _slots(self, node):
        return [self._by_id[s["m_Id"]] for s in node.get("m_Slots", []) if s["m_Id"] in self._by_id]

    def _node_sources(self, nid, slot) -> frozenset:
        """一个节点输出槽往上游追到的来源（shadergraph 是无环图，按节点和槽记住结果）。"""
        key = (nid, slot)
        if key not in self._memo:
            self._memo[key] = frozenset(self._trace(nid, slot))
        return self._memo[key]

    def _trace(self, nid, slot) -> set:
        node = self._by_id[nid]
        k = self._kind(node).removesuffix("Node")
        if k == "Property":
            prop = self._by_id.get(node.get("m_Property", {}).get("m_Id"), {})
            return {prop.get("m_OverrideReferenceName") or prop.get("m_DefaultReferenceName") or "?"}
        if k in ("SampleTexture2D", "SampleTexture2DLOD"):
            out = {s.get("m_DisplayName") for s in self._slots(node) if s.get("m_Id") == slot}
            channel = next(iter(out), "RGBA")
            tex = set()
            rest = set()
            for s in self._slots(node):
                if s.get("m_SlotType") != 0 or (nid, s["m_Id"]) not in self._in:
                    continue
                src = self._node_sources(*self._in[(nid, s["m_Id"])])
                (tex if "Texture" in s.get("m_DisplayName", "") else rest).update(src)
            found = {f"{t}.{channel}" for t in tex} or {f"(内嵌贴图).{channel}"}
            if k == "SampleTexture2DLOD":
                found.add(k)
            return found | rest
        found = {k} if k in _NOTABLE_NODES else set()
        for s in self._slots(node):
            if s.get("m_SlotType") == 0 and (nid, s["m_Id"]) in self._in:
                found |= self._node_sources(*self._in[(nid, s["m_Id"])])
        return found

    def sources(self, block: str) -> frozenset:
        """块（如 "SurfaceDescription.Metallic"）用到的来源；块不存在或没连线时为空。"""
        nid = self.blocks.get(block)
        if nid is None:
            return frozenset()
        found = set()
        for s in self._slots(self._by_id[nid]):
            if (nid, s["m_Id"]) in self._in:
                found |= self._node_sources(*self._in[(nid, s["m_Id"])])
        return frozenset(found)

    def fresnel_terms(self) -> list:
        """自发光里的菲涅尔项：[(指数来源 frozenset，空表示常数), 乘上去的因子 frozenset)]。从菲涅尔节点往下游
        顺着乘法走，收集另一边的来源，走到不是乘法的节点为止。"""
        terms = []
        for nid, node in self._by_id.items():
            if self._kind(node) != "FresnelNode":
                continue
            power = frozenset()
            out_slot = None
            for s in self._slots(node):
                if s.get("m_SlotType") == 0 and s.get("m_DisplayName") == "Power" and (nid, s["m_Id"]) in self._in:
                    power = frozenset(self._node_sources(*self._in[(nid, s["m_Id"])]))
                if s.get("m_SlotType") == 1:
                    out_slot = s["m_Id"]
            stack = [((nid, out_slot), frozenset())]
            while stack:
                src, factors = stack.pop()
                users = self._out.get(src, [])
                if not users:
                    terms.append((power, factors))
                for dst_node, dst_slot in users:
                    dst = self._by_id[dst_node]
                    if self._kind(dst) != "MultiplyNode":
                        terms.append((power, factors))
                        continue
                    other = set()
                    out = None
                    for s in self._slots(dst):
                        if s.get("m_SlotType") == 0 and s["m_Id"] != dst_slot and (dst_node, s["m_Id"]) in self._in:
                            other |= self._node_sources(*self._in[(dst_node, s["m_Id"])])
                        if s.get("m_SlotType") == 1:
                            out = s["m_Id"]
                    stack.append(((dst_node, out), factors | other))
        return sorted(set(terms), key=lambda t: (sorted(t[0]), sorted(t[1])))


# ---- 着色器效果 → Godot 参数 ----

def _names(items, limit=6) -> str:
    items = sorted(items)
    return "、".join(items[:limit]) + (f" 等 {len(items)} 个" if len(items) > limit else "")


# 主着色器 DonutAvatar 的自发光（Godot 现有映射：_Ke 平光、_Kao 遮蔽、_FresnelHighLight 白色边光）用到的来源。
_BASE_EMISSION = {"_BaseColor.RGBA", "_Ke", "_SkinSSSColor", "_AO.R", "_Kao", "_FresnelHighLight", "_HighLight",
                  "_FinalIntensity", "Fresnel", "NormalVector", "ViewDirection"}
_BASE_COLOR = {"_BaseColor.RGBA", "_Kd", "_FinalIntensity"}
_VERTEX_PASSTHROUGH = {"Position", "NormalVector"}


def godot_features(g: Graph, fx: dict = None) -> dict:
    """着色器在 Godot 这边怎么做：{"blend": opaque|alpha|clip, "double_sided", "metallic": None|"const"|"tex",
    "roughness_tex", "occlusion", "rim": [边光项], "mask_emission", "approx": [近似的说明], "unsupported": [原因]}。
    边光项：{"color": 颜色参数或 None（贴图色）, "power": 指数参数, "scale": [乘上去的参数]}。
    fx 是字典时（第四批，SEN-C-460），avatar_toon_fx 能做的效果（顶点飘动、自发光贴图、星星、正反面不同底色、
    常数透明度）不算转不了，认出来的记进 fx（见 _fx_wpo、_fx_base、_fx_emission）。"""
    f = {"blend": "alpha" if g.transparent else "clip" if g.alpha_clip else "opaque",
         "double_sided": g.two_sided, "metallic": None, "metallic_scale": None, "roughness_tex": False,
         "occlusion": None, "rim": [], "mask_emission": None, "flicker": False, "approx": [],
         "unsupported": []}
    bad = f["unsupported"]
    if g.lit is False:
        bad.append("无光照（Unlit）着色器")
    elif g.lit is None:
        bad.append("不是 URP Lit/Unlit 着色器")
    for block in sorted(g.blocks):
        if block.startswith("VertexDescription.") and g.sources(block) - _VERTEX_PASSTHROUGH:
            if fx is not None and block == "VertexDescription.Position" and _fx_wpo(g, fx):
                continue
            bad.append("顶点动画（" + _names(g.sources(block) - _VERTEX_PASSTHROUGH) + "）")
            break
    used = set().union(*(g.sources(b) for b in g.blocks)) if g.blocks else set()
    for special, why in (("CustomFunction", "自定义函数节点（水晶、镭射类）"), ("SampleCubemap", "立方体贴图（反射、星空类）")):
        if special in used and not (fx is not None and special == "SampleCubemap" and _fx_cube_in_emission_only(g)):
            bad.append(why)
    extra = g.sources("SurfaceDescription.BaseColor") - _BASE_COLOR
    if extra and fx is not None:
        extra = _fx_base(extra, fx)
    if extra:
        bad.append("底色不止一张贴图（" + _names(extra) + "）")
    smooth = g.sources("SurfaceDescription.Smoothness")
    if smooth == {"_Ksmooth", "_AO.G"}:
        f["roughness_tex"] = True
    elif smooth - {"_Ksmooth"}:
        bad.append("光滑度来源不认识（" + _names(smooth) + "）")
    metal = g.sources("SurfaceDescription.Metallic")
    if metal == {"_M"}:
        f["metallic"] = "const"; f["metallic_scale"] = "_M"
    elif metal == {"_AO.B"}:
        f["metallic"] = "tex"
    elif metal == {"_AO.B", "_KMetallic"}:
        f["metallic"] = "tex"; f["metallic_scale"] = "_KMetallic"
    elif metal:
        bad.append("金属度来源不认识（" + _names(metal) + "）")
    occ = g.sources("SurfaceDescription.Occlusion")
    if occ == {"_AO.R", "_KAo"}:
        f["occlusion"] = "_KAo"
    elif occ == {"_AO.R"}:
        f["occlusion"] = 1.0
    elif occ:
        bad.append("遮蔽来源不认识（" + _names(occ) + "）")
    alpha = g.sources("SurfaceDescription.Alpha")
    if alpha - {"_BaseColor.A"}:
        if fx is not None and alpha - {"_BaseColor.A"} <= {"_AlphaUseTexOrFloat", "_Alpha"}:
            fx["alpha_switch"] = True   # _AlphaUseTexOrFloat 关时透明度用常数 _Alpha
        else:
            bad.append("透明度来源不认识（" + _names(alpha) + "）")
    if g.sources("SurfaceDescription.AlphaClipThreshold"):
        bad.append("镂空阈值接了连线")
    if g.sources("SurfaceDescription.NormalTS"):
        bad.append("法线贴图")
    for block in g.blocks:
        if block.startswith("SurfaceDescription.") and block.split(".")[1] in ("Specular", "CoatMask", "CoatSmoothness") \
                and g.sources(block):
            bad.append(f"{block.split('.')[1]} 输出")
    emission = set(g.sources("SurfaceDescription.Emission"))
    allowed = set(_BASE_EMISSION)
    for power, factors in g.fresnel_terms():
        if not power:
            continue   # 常数指数 1.5 的白色边光：主着色器的 _FresnelHighLight，Godot 现有映射
        colors = {p for p in factors if g.props.get(p) == "Color"}
        floats = sorted(p for p in factors if g.props.get(p) == "Vector1")
        if len(colors) == 1 and factors <= colors | set(floats):
            f["rim"].append({"color": next(iter(colors)), "power": sorted(power)[0], "scale": floats})
        elif "_BaseColor.RGBA" in factors and factors <= {"_BaseColor.RGBA"} | set(floats):
            f["rim"].append({"color": None, "power": sorted(power)[0], "scale": floats})
        else:
            bad.append("边光的乘数不认识（" + _names(factors) + "）")
            continue
        if len(power) != 1 or g.props.get(sorted(power)[0]) != "Vector1":
            bad.append("边光指数不是单个参数（" + _names(power) + "）")
        allowed |= set(power) | set(factors)
    if "_AO.A" in emission:
        k = {p for p in emission if g.props.get(p) == "Vector1" and "Mask" in p}
        color = {r["color"] for r in f["rim"] if r["color"]}
        if len(k) == 1 and len(color) == 1:
            f["mask_emission"] = next(iter(k))
            allowed |= {"_AO.A"} | k
        else:
            bad.append("A 通道发光遮罩认不出强度或颜色")
    if g.transparent:
        allowed.add("_BaseColor.A")   # 透明的自发光乘透明度：Godot 的透明变体同样乘
    if "Time" in emission:
        f["flicker"] = True   # 白色边光（_FresnelHighLight）随时间闪烁：材质里这道边光是 0 时看不出来
        allowed.add("Time")
    rest = emission - allowed
    if rest and fx is not None:
        rest = _fx_emission(rest, fx)
    if rest:
        bad.append("自发光来源不认识（" + _names(rest) + "）")
    if len(f["rim"]) > 1:
        bad.append(f"有 {len(f['rim'])} 道彩色边光")
    return f


# ---- 第四批：各包自带着色器（SEN-C-460） ----

# 顶点飘动（*_WPO、skin30、wpo、DonutAvatar_WPO 一族）的顶点位置用到的来源。
_WPO = {"(内嵌贴图).R", "(内嵌贴图).RGBA", "SampleTexture2DLOD", "_wpo_intensity", "_wpo_speed", "_Intensity", "_Speed",
        "_WPOMask.R", "_WPOTex.RGBA", "_XY_Or_YZ", "Position"}
# 闪烁的星星（Skin45）：_StarColor × saturate(内嵌贴图.A × 溶解(内嵌贴图.R, fract(time × 2))) × _StariIntensity。
_STAR = {"_StarColor", "(内嵌贴图).A", "(内嵌贴图).R", "Time", "_StariIntensity"}


def wpo_axes(g: Graph):
    """飘动方向：(axis_a, axis_b 或 None)，Unity 模型坐标。DonutAvatar_WPO 一族是 lerp(a, b, _XY_Or_YZ)，其余只有一个
    Vector3（skin29 是 (0, 1, 1)，skin30 和 wpo 是 (1, 1, 0)）。认不出返回 None。"""
    nid = g.blocks.get("VertexDescription.Position")
    if nid is None:
        return None
    nodes = g.upstream(nid)
    for n in nodes:
        o = g._by_id[n]
        t_slot = next((s["m_Id"] for s in g._slots(o) if s.get("m_DisplayName") == "T"), None)
        if g._kind(o) == "LerpNode" and (n, t_slot) in g._in and g._node_sources(*g._in[(n, t_slot)]) == {"_XY_Or_YZ"}:
            a, b = g.input_node(n, "A"), g.input_node(n, "B")
            if a and b and g._kind(g._by_id[a]) == g._kind(g._by_id[b]) == "Vector3Node":
                return g.vector3(a), g.vector3(b)
    vec3 = [n for n in nodes if g._kind(g._by_id[n]) == "Vector3Node"]
    return (g.vector3(vec3[0]), None) if len(vec3) == 1 else None


def _fx_wpo(g: Graph, fx: dict) -> bool:
    src = g.sources("VertexDescription.Position")
    axes = wpo_axes(g) if src <= _WPO and "SampleTexture2DLOD" in src else None
    if axes is None:
        return False
    fx["wpo"] = {"axes": list(axes), "xy": "_XY_Or_YZ" if "_XY_Or_YZ" in src else None,
                 "intensity": "_wpo_intensity" if "_wpo_intensity" in src else "_Intensity",
                 "speed": "_wpo_speed" if "_wpo_speed" in src else "_Speed"}
    return True


def _fx_cube_in_emission_only(g: Graph) -> bool:
    """skin30_alpha：立方体贴图只在自发光里、乘 _CubeIntensity，近似时不做这一项。"""
    return "_CubeIntensity" in g.props and all("SampleCubemap" not in g.sources(b) for b in g.blocks
                                               if b != "SurfaceDescription.Emission")


def _fx_base(extra: set, fx: dict) -> set:
    """底色里多出来的：正反面不同底色（TwoSideSignColor）、星星（Skin45 把星星也加进底色）。返回还认不出的。"""
    if "_BaseColor_1.RGBA" in extra and extra <= {"_BaseColor_1.RGBA", "NormalVector", "ViewDirection"}:
        fx["back_tex"] = True
        return set()
    if extra == {"_BaseColor.A"}:
        # DonutAvatar_WPOTwoSide：不透明，底色和自发光却乘了贴图的 A。衣服贴图 A 都是 1，按不乘画。
        fx.setdefault("approx", []).append("底色乘贴图 A 通道那一下不做（不透明贴图 A 是 1）")
        fx["alpha_times"] = True
        return set()
    if extra <= {"_BaseTexPower", "_BasePower"}:
        fx["albedo_power"] = next(iter(extra))   # skin29_Fresnel：底色也先取次方
        return set()
    if "_StarColor" in extra and extra <= _STAR:
        fx["star"] = True
        return set()
    return extra


def _fx_emission(rest: set, fx: dict) -> set:
    """自发光里多出来的，avatar_toon_fx 能做的记进 fx，返回还认不出的。"""
    rest = set(rest)
    for p in ("_BaseTexPower", "_BasePower"):
        if p in rest:
            fx["base_power"] = p
            rest -= {p, "_Kd"}   # skin30_alpha 是 (底色 × _Kd) 的次方
    if fx.get("back_tex"):
        rest -= {"_BaseColor_1.RGBA", "NormalVector", "ViewDirection"}   # 自发光里的底色也分正反面
    if fx.get("alpha_times"):
        rest.discard("_BaseColor.A")
    if "_EmissiveTex.RGBA" in rest:
        fx["emissive"] = {"strength": "_EmissiveIntensity"}
        rest -= {"_EmissiveTex.RGBA", "_EmissiveIntensity"}
        if "_DistortIntensity" in rest:
            # skin30_alpha：流光贴图按 _Tilling、_Panner × _Speed 滚动，一张内嵌贴图扭动 uv，再乘一张内嵌遮罩。
            fx["emissive"].update(tiling="_Tilling", panner="_Panner", speed="_Speed", distort="_DistortIntensity", mask=True)
            rest -= {"_Tilling", "_Panner", "_Speed", "_DistortIntensity", "(内嵌贴图).RGBA", "Time"}
        if "SampleCubemap" in rest:
            fx.setdefault("approx", []).append("立方体贴图那一项（_CubeIntensity）不做")
            rest -= {"SampleCubemap", "_CubeIntensity", "NormalVector", "ViewDirection"}
    if "_StariIntensity" in rest:
        fx["star"] = True
        rest -= _STAR
    if "_rotatorStarIntensity" in rest:
        fx["star_spin"] = True
        rest -= {"_rotatorStarIntensity", "(内嵌贴图).RGBA", "Time"}
    if "_MaskColor" in rest and "(内嵌贴图).G" in rest:
        fx["mask_color"] = True
        rest -= {"_MaskColor", "(内嵌贴图).G"}
    return rest


def fx_params(fx: dict, mat: dict) -> dict:
    """fx 效果 + 材质里存的值 → 配方里这条材质要加的：floats、colors、vectors、flags 和 fx_textures（贴图用途 → 由
    batch.py 按文件名找：wpo_mask、emissive、emissive_mask、back、star、star_dissolve、star_spin、star_spin2、mask；
    noise 是基础包里自制的 wpo_noise.png）。强度是 0 的效果不加（也不找贴图）。"""
    floats, colors = mat.get("floats", {}), mat.get("colors", {})
    fl, co, vec, flags, roles = {}, {}, {}, {}, {}
    w = fx.get("wpo")
    if w and floats.get(w["intensity"], 0.0):
        a, b = w["axes"]
        t = floats.get(w["xy"], 0.0) if w["xy"] else 0.0
        axis = [a[i] + ((b or a)[i] - a[i]) * t for i in range(3)]
        fl.update(wpo_intensity=floats[w["intensity"]], wpo_speed=floats.get(w["speed"], 0.0))
        vec["wpo_axis"] = [-axis[0], axis[1], axis[2]]   # Unity x → Godot -x
        roles.update(wpo_noise_tex="noise", wpo_mask_tex="wpo_mask")
    if fx.get("base_power") and floats.get(fx["base_power"], 1.0) != 1.0:
        fl["base_tex_power"] = floats[fx["base_power"]]
    if fx.get("albedo_power") and floats.get(fx["albedo_power"], 1.0) != 1.0:
        fl["albedo_tex_power"] = floats[fx["albedo_power"]]
    e = fx.get("emissive")
    if e and floats.get(e["strength"], 1.0):
        fl["emission_tex_strength"] = floats.get(e["strength"], 1.0)
        roles["emission_tex"] = "emissive"
        if e.get("distort"):
            tiling = colors.get(e["tiling"], [1.0, 1.0])
            panner = colors.get(e["panner"], [0.0, 0.0])
            speed = floats.get(e["speed"], 0.0)
            vec["emission_tex_tiling"] = [tiling[0], tiling[1]]
            vec["emission_tex_scroll"] = [panner[0] * speed, -panner[1] * speed]   # Godot 的 V 朝向相反
            fl["distort_strength"] = floats.get(e["distort"], 0.0)
            roles.update(distort_tex="noise", emission_mask_tex="emissive_mask")
    if fx.get("star") and floats.get("_StariIntensity", 1.0):
        fl.update(star_strength=floats.get("_StariIntensity", 1.0), star_speed=2.0)
        co["star_color"] = colors.get("_StarColor", [0.0, 0.53, 1.0, 1.0])
        roles.update(star_tex="star", star_dissolve_tex="star_dissolve")
    if fx.get("star_spin") and floats.get("_rotatorStarIntensity", 0.0):
        fl["star_spin_strength"] = floats["_rotatorStarIntensity"]
        roles.update(star_spin_tex="star_spin", star_spin_tex2="star_spin2")
    if fx.get("mask_color") and any(colors.get("_MaskColor", [0.0, 0.0, 0.0])[:3]):
        co["mask_color"] = colors["_MaskColor"]
        roles["mask_tex"] = "mask"
    if fx.get("back_tex"):
        flags["use_back_tex"] = True
        roles["back_tex"] = "back"
    if fx.get("alpha_switch") and floats.get("_AlphaUseTexOrFloat", 1.0) == 0.0:
        fl["alpha_value"] = floats.get("_Alpha", 1.0)
    return {k: v for k, v in (("floats", fl), ("colors", co), ("vectors", vec), ("flags", flags), ("fx_textures", roles)) if v}


def particle_draw(g: Graph) -> dict:
    """粒子材质的着色器（S_A_Tex_Add、S_A_Tex、bubble 等不受光的）→ avatar_fx_particle 的设置：混合方式（URP 透明的
    AlphaMode 2 是叠加，其余透明和不透明都按半透明）、颜色取不取贴图、透明度取贴图 A 还是 R、粒子颜色乘几次。"""
    base = g.sources("SurfaceDescription.BaseColor")
    alpha = g.sources("SurfaceDescription.Alpha")
    nid = g.blocks.get("SurfaceDescription.BaseColor")
    vcol = sum(1 for n in g.upstream(nid) if g._kind(g._by_id[n]) == "VertexColorNode") if nid else 0
    return {"blend": "add" if g.transparent and g.alpha_mode == 2 else "mix",
            "color_from_texture": any(s.endswith(".RGBA") and not s.startswith("_Color") for s in base),
            "alpha_from_red": any(s.endswith(".R") for s in alpha) and not any(s.endswith(".A") for s in alpha),
            "vertex_color_power": vcol}


# 水晶（skin87、skin88 用的着色器快照里没有；DonutAvatar_Crystal 一族）：材质参数 → avatar_crystal 的参数。
_CRYSTAL_PROPS = {"_BaseMap", "_ORMEMap", "_CubeMap"}
_CRYSTAL_FLOATS = {"_FresnelPower": "fresnel_power", "_Ao": "ao_add", "_Metallic": "metallic_add",
                   "_CubeMapIntensity": "cube_intensity", "_ReflectAmount": "reflect_amount",
                   "_RefractAmount": "refract_amount", "_EmissionIntensity": "emission_intensity",
                   "_FinalIntensity": "final_intensity"}
_CRYSTAL_COLORS = {"_Color": "tint", "_EmissionColor": "emission_color", "_FresnelColor": "fresnel_color"}


def crystal_params(mat: dict) -> dict:
    floats, colors = mat.get("floats", {}), mat.get("colors", {})
    fl = {v: floats[k] for k, v in _CRYSTAL_FLOATS.items() if k in floats}
    smooth = floats.get("_Smooth", floats.get("_Rough"))
    if smooth is not None:
        fl["smooth_amount"] = smooth
    co = {v: [c[0], c[1], c[2], 1.0] for k, v in _CRYSTAL_COLORS.items() if (c := colors.get(k))}
    return {"shader": "crystal", "floats": fl, "colors": co, "fx_textures": {"orme_tex": "orme"}}


def material_params(f: dict, mat: dict) -> dict:
    """着色器效果 + 材质里存的值 → 配方里这条材质的额外字段（只放和主着色器不同的，主着色器的材质一个都不加，
    已转好的部件配方不变）：blend、double_sided、colors、floats、flags、needs_orm。"""
    out = {}
    floats = mat.get("floats", {})
    colors = mat.get("colors", {})
    if f["blend"] != "opaque":
        out["blend"] = f["blend"]
    if f["double_sided"]:
        out["double_sided"] = True
    extra_floats, flags = {}, {}
    if f["rim"]:
        rim = f["rim"][0]
        scale = 1.0
        for p in rim["scale"]:
            scale *= floats.get(p, 1.0)
        extra_floats["rim_power"] = floats.get(rim["power"], 1.0)
        if rim["color"]:
            c = colors.get(rim["color"], [0.0, 0.0, 0.0, 1.0])
            out["colors"] = {"rim_color": [c[0] * scale, c[1] * scale, c[2] * scale, 1.0]}
        else:
            extra_floats["rim_tex_strength"] = scale
    if f["mask_emission"]:
        extra_floats["mask_emission"] = floats.get(f["mask_emission"], 0.0)
    if f["metallic"] == "const":
        extra_floats["metallic"] = floats.get(f["metallic_scale"], 0.0)
    elif f["metallic"] == "tex":
        extra_floats["metallic"] = floats.get(f["metallic_scale"], 1.0) if f["metallic_scale"] else 1.0
        flags["metallic_from_tex"] = True
    if f["roughness_tex"]:
        flags["roughness_from_tex"] = True
    if f["occlusion"] is not None:
        extra_floats["occlusion_strength"] = floats.get(f["occlusion"], 1.0) if isinstance(f["occlusion"], str) \
            else float(f["occlusion"])
        # 遮蔽改由 ORM 的 R × occlusion_strength 做；主着色器那道 mix(1, R, ao_strength)（_Kao，没存时默认 0.3）
        # 也压同一张贴图的 R，两道相乘遮蔽就算了两次（SEN-C-455#6，V-1629），所以关掉。
        extra_floats["ao_strength"] = 0.0
    if extra_floats:
        out["floats"] = extra_floats
    if flags:
        out["flags"] = flags
    if flags or f["mask_emission"] or f["occlusion"] is not None:
        out["needs_orm"] = True
    return out


# ---- 着色器编号 → shadergraph ----

def load_shader_table(groups_dirs) -> dict:
    """Addressables 组里着色器条目的编号 → 工程内路径（Assets/...）。"""
    table = {}
    for d in groups_dirs:
        for asset in sorted(Path(d).glob("*.asset")):
            text = asset.read_text(encoding="utf-8", errors="replace")
            for guid, addr in re.findall(r"m_GUID:\s*([0-9a-f]{32})\s*\n\s*m_Address:\s*(.+)", text):
                addr = addr.strip()
                if addr.endswith((".shadergraph", ".shader")):
                    table[guid] = addr
    return table


class ShaderIndex:
    """快照里的着色器：先查 Addressables 组（加 overrides.json 的 "_shaders" 手工对照），查不到的按材质存的参数名
    比对快照里还没认领的 shadergraph。resolve(编号) 返回 {"graphs": [Graph], "how": 认法, "note": 说明}。"""

    def __init__(self, unity_root, groups_dirs=(), pinned=None, char_rel="Assets/_Gensen/Characters", embedded=False,
                 extra_roots=()):
        self.root = Path(unity_root)
        # SEN-C-460：快照外补拷的目录（H-229 的 <快照>-extra：Vfx、General、Shaders），Addressables 指到那里的着色器在这里找。
        self.extra_roots = [Path(r) for r in extra_roots]
        self.char = self.root / char_rel
        self.table = load_shader_table(groups_dirs)
        self.table.update(pinned or {})
        # SEN-C-460：比对时把节点里直接选的贴图（材质存成 _SampleTexture2D_<节点>… 的参数）也算作着色器的参数，
        # skin45、skin46 的自带着色器靠它才认得出。第一到三批不开（结果和以前一样）。
        self.embedded = embedded
        self._graphs = {}
        self._mat_props = None
        self._cache = {}

    def graph(self, rel: str):
        if rel not in self._graphs:
            p = next((r / rel for r in [self.root] + self.extra_roots if (r / rel).is_file()), self.root / rel)
            self._graphs[rel] = Graph(p, rel) if p.is_file() and p.suffix == ".shadergraph" else None
        return self._graphs[rel]

    def _materials(self) -> dict:
        """快照里每个着色器编号下所有材质存过的参数名。"""
        if self._mat_props is None:
            self._mat_props = {}
            for p in sorted(self.char.rglob("*.mat")):
                text = p.read_text(encoding="utf-8", errors="replace")
                m = re.search(r"m_Shader: \{fileID: -?\d+, guid: ([0-9a-f]{32})", text)
                if m:
                    props = set(re.findall(r"^    - (\w+):", text, re.M)) - _UNITY_PROPS
                    self._mat_props.setdefault(m.group(1), []).append(props)
        return self._mat_props

    def _legacy(self) -> set:
        """Addressables 里认得的、用得最多的着色器（主着色器）的材质里一半以上都存着的参数：老版本留下来的，
        换了着色器也会带着，比对时不算数。"""
        mats = [m for g, m in self._materials().items() if g in self.table]
        if not mats:
            return set()
        main = max(mats, key=len)
        n = Counter(p for props in main for p in props)
        return {p for p, c in n.items() if c >= len(main) / 2}

    def resolve(self, guid: str) -> dict:
        if guid in self._cache:
            return self._cache[guid]
        if guid in self.table:
            g = self.graph(self.table[guid])
            res = {"graphs": [g] if g else [], "how": "addressables",
                   "note": "" if g else f"快照里没有 {self.table[guid]}"}
        else:
            res = self._fingerprint(guid)
        self._cache[guid] = res
        return res

    def _fingerprint(self, guid: str) -> dict:
        mats = self._materials().get(guid, [])
        if not mats:
            return {"graphs": [], "how": "none", "note": "快照里没有用这个着色器的材质"}
        claimed = set(self.table.values())
        freq = Counter(p for props in mats for p in props)
        common = {p for p, c in freq.items() if c >= len(mats) / 2}
        core = {p for p, c in freq.items() if c >= 0.9 * len(mats)}
        if self.embedded:
            # 改过着色器后材质里会留下已经删掉的节点贴图（skin45 的材质比 Skin45.shadergraph 多一张），不算缺。
            core = {p for p in core if not _EMBEDDED.match(p)}
        legacy = self._legacy()
        cands = []
        for p in sorted(self.char.rglob("*.shadergraph")):
            rel = p.relative_to(self.root).as_posix()
            if rel in claimed:
                continue
            g = self.graph(rel)
            props = set(g.props) - _UNITY_PROPS
            if self.embedded:
                props |= g.embedded & common
            if props and props <= common:
                missing = core - props - legacy
                cands.append(((-len(missing), len(props)), g, missing))
        if not cands:
            return {"graphs": [], "how": "none", "note": "快照里没有参数对得上的着色器"}
        best = max(score for score, _, _ in cands)
        graphs = [g for score, g, _ in cands if score == best]
        missing = next(m for score, _, m in cands if score == best)
        if missing:
            return {"graphs": [], "how": "none",
                    "note": "快照里没有参数对得上的着色器（材质都带 " + _names(missing) + "）"}
        return {"graphs": graphs, "how": "fingerprint", "note": "按参数名比对：" + " / ".join(g.name for g in graphs)}


_RENDER_ONLY = ("blend", "double_sided")


def _common_wpo(feats: list):
    """几个候选着色器只差顶点飘动方向时（skin68 cloth67：DonutAvatar_WPO 是 (1,1,1)，WPOTwoSide 一族是 (0,1,1)），
    方向按多数取、一样多取第一个，把各候选的 fx 改成同一份，返回第一个候选；差别不止这个时返回 None。"""
    wpos = [x.get("fx", {}).get("wpo") for x in feats]
    if not all(wpos) or len({json.dumps(w["axes"]) for w in wpos}) == 1:
        return None
    counts = Counter(json.dumps(w["axes"]) for w in wpos)
    best = max(counts, key=lambda k: (counts[k], -[json.dumps(w["axes"]) for w in wpos].index(k)))
    for x in feats:
        x["fx"] = dict(x["fx"], wpo=dict(x["fx"]["wpo"], axes=json.loads(best)))
        x["fx"]["wpo_note"] = "几个候选着色器的飘动方向不一样，按多数取"
    return feats[0]


def classify(index: ShaderIndex, mat_path, fx: bool = False) -> dict:
    """一个材质在 Godot 这边的转换结果：{"shader": 着色器名, "how", "status": ok|approx|unsupported,
    "notes": [说明], "params": material_params 的结果, "floats": extract_floats 的结果}。
    比对出几个候选、差别只在双面/镂空/投影时，按最宽的做（双面、镂空）并记成近似；差别更大就记成转不了。
    转不了的材质只用主着色器的参数（和以前一样），notes 写原因。
    fx（第四批，SEN-C-460）：各包自带着色器能做的效果交给 avatar_toon_fx（params 带 "shader": "fx"）；水晶材质交给
    avatar_crystal（"shader": "crystal"），着色器快照里没有时按材质参数认、记成近似。"""
    mat = read_material(mat_path)
    res = index.resolve(mat["shader"]) if mat["shader"] else {"graphs": [], "how": "none", "note": "材质没有着色器"}
    out = {"shader": " / ".join(g.name for g in res["graphs"]) or "?", "how": res["how"], "status": "ok",
           "notes": [res["note"]] if res["note"] and len(res["graphs"]) <= 1 else [], "params": {},
           "floats": extract_floats(mat_path)}
    group = index._materials().get(mat["shader"], []) if fx else []
    if fx and group and all(_CRYSTAL_PROPS <= p for p in group) and \
            (not res["graphs"] or all("Crystal" in g.name for g in res["graphs"])):
        out["params"] = crystal_params(mat)
        if not res["graphs"]:
            out.update(shader="水晶（快照里没有）", status="approx",
                       notes=["快照里没有这个着色器，参数名同 DonutAvatar_Crystal（_Rough 换成 _Smooth），按它的算式做"])
        elif any("CustomFunction" in g.sources(b) for g in res["graphs"] for b in g.blocks):
            out["status"] = "approx"
            out["notes"].append("星空、流星的自定义函数不做")
        out["notes"].append("立方体环境贴图认不出是哪张，用自制的 crystal_env.png")
        out["status"] = "approx"
        return out
    if not res["graphs"]:
        out["status"] = "unsupported"
        return out
    fxs = [{} if fx else None for _ in res["graphs"]]
    feats = [godot_features(g, d) for g, d in zip(res["graphs"], fxs)]
    for f, d in zip(feats, fxs):
        if d:
            f["fx"] = d
            f["approx"] = f["approx"] + d.get("approx", [])
    f = feats[0]
    if len(feats) > 1:
        def core(x):
            out = {k: (json.dumps(v, sort_keys=True) if isinstance(v, (list, dict)) else v) for k, v in x.items()
                   if k not in _RENDER_ONLY + ("approx", "flicker", "fx")}
            if x.get("fx"):
                out["fx"] = json.dumps({k: v for k, v in x["fx"].items() if k not in ("approx", "wpo_note", "alpha_times")}, sort_keys=True)
            return out
        f = _common_wpo(feats) or f
        if any(core(x) != core(f) for x in feats[1:]):
            out["status"] = "unsupported"
            out["notes"].append("着色器认不准：" + res["note"] + "，效果不同")
            return out
        f = dict(f)
        if f.get("fx", {}).get("wpo_note"):
            out["notes"].append(f["fx"]["wpo_note"])
        if len({x["blend"] for x in feats}) > 1:
            f["blend"] = "alpha" if any(x["blend"] == "alpha" for x in feats) else "clip"
        f["double_sided"] = any(x["double_sided"] for x in feats)
        f["flicker"] = any(x["flicker"] for x in feats)
        out["notes"].append(res["note"] + "，差别只在正反面/镂空/投影，按" +
                            ("双面" if f["double_sided"] else "单面") + ("、镂空" if f["blend"] == "clip" else "") + "转")
        out["status"] = "approx"
    if f["unsupported"]:
        out["status"] = "unsupported"
        out["notes"] += f["unsupported"]
        return out
    if f["flicker"] and mat["floats"].get("_FresnelHighLight", 0.0) > 0.0:
        f = dict(f, approx=f["approx"] + ["白色边光随时间闪烁的那部分不做"])
    if f["approx"]:
        out["notes"] += f["approx"]
        out["status"] = "approx"
    out["params"] = material_params(f, mat)
    if f.get("fx"):
        extra = fx_params(f["fx"], mat)
        if extra:
            p = out["params"]
            p["shader"] = "fx"
            for k, v in extra.items():
                p[k] = {**p.get(k, {}), **v}
    return out
