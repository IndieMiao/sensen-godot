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


def godot_features(g: Graph) -> dict:
    """着色器在 Godot 这边怎么做：{"blend": opaque|alpha|clip, "double_sided", "metallic": None|"const"|"tex",
    "roughness_tex", "occlusion", "rim": [边光项], "mask_emission", "approx": [近似的说明], "unsupported": [原因]}。
    边光项：{"color": 颜色参数或 None（贴图色）, "power": 指数参数, "scale": [乘上去的参数]}。"""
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
            bad.append("顶点动画（" + _names(g.sources(block) - _VERTEX_PASSTHROUGH) + "）")
            break
    used = set().union(*(g.sources(b) for b in g.blocks)) if g.blocks else set()
    for special, why in (("CustomFunction", "自定义函数节点（水晶、镭射类）"), ("SampleCubemap", "立方体贴图（反射、星空类）")):
        if special in used:
            bad.append(why)
    extra = g.sources("SurfaceDescription.BaseColor") - _BASE_COLOR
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
    if emission - allowed:
        bad.append("自发光来源不认识（" + _names(emission - allowed) + "）")
    if len(f["rim"]) > 1:
        bad.append(f"有 {len(f['rim'])} 道彩色边光")
    return f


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

    def __init__(self, unity_root, groups_dirs=(), pinned=None, char_rel="Assets/_Gensen/Characters"):
        self.root = Path(unity_root)
        self.char = self.root / char_rel
        self.table = load_shader_table(groups_dirs)
        self.table.update(pinned or {})
        self._graphs = {}
        self._mat_props = None
        self._cache = {}

    def graph(self, rel: str):
        if rel not in self._graphs:
            p = self.root / rel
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
        legacy = self._legacy()
        cands = []
        for p in sorted(self.char.rglob("*.shadergraph")):
            rel = p.relative_to(self.root).as_posix()
            if rel in claimed:
                continue
            g = self.graph(rel)
            props = set(g.props) - _UNITY_PROPS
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


def classify(index: ShaderIndex, mat_path) -> dict:
    """一个材质在 Godot 这边的转换结果：{"shader": 着色器名, "how", "status": ok|approx|unsupported,
    "notes": [说明], "params": material_params 的结果, "floats": extract_floats 的结果}。
    比对出几个候选、差别只在双面/镂空/投影时，按最宽的做（双面、镂空）并记成近似；差别更大就记成转不了。
    转不了的材质只用主着色器的参数（和以前一样），notes 写原因。"""
    mat = read_material(mat_path)
    res = index.resolve(mat["shader"]) if mat["shader"] else {"graphs": [], "how": "none", "note": "材质没有着色器"}
    out = {"shader": " / ".join(g.name for g in res["graphs"]) or "?", "how": res["how"], "status": "ok",
           "notes": [res["note"]] if res["note"] and len(res["graphs"]) <= 1 else [], "params": {},
           "floats": extract_floats(mat_path)}
    if not res["graphs"]:
        out["status"] = "unsupported"
        return out
    feats = [godot_features(g) for g in res["graphs"]]
    f = feats[0]
    if len(feats) > 1:
        def core(x):
            return {k: (json.dumps(v, sort_keys=True) if isinstance(v, (list, dict)) else v) for k, v in x.items()
                    if k not in _RENDER_ONLY + ("approx", "flicker")}
        if any(core(x) != core(f) for x in feats[1:]):
            out["status"] = "unsupported"
            out["notes"].append("着色器认不准：" + res["note"] + "，效果不同")
            return out
        f = dict(f)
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
    return out
