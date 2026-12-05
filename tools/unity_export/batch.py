"""按 Unity 目录整批转换部件（SEN-C-429 第一批起）：目录里的每个 ap_*.asset 都出一份配方，
不像 samples.json 那样逐件点名。

samples.json 那条路靠目录约定找模型和贴图，换色变体、配饰包子目录、一包两个蒙皮模型这些情况
都找不准（SEN-C-428 第 7 节）。这里改用快照里没被加密的引用：
- 蒙皮件：部件定义的 mesh 引用里，guid 是模型文件的编号，fileID 由网格名算出。同一 guid 的部件
  共用一个模型；模型按“包里哪个 FBX 含有这些部件的网格”认出来，网格名直接读 FBX。
- 挂点件：socketPrefab 的 fileID 能反查出预制体（SEN-C-428 第 0 节），模型是预制体同名的 FBX。
- 贴图和材质参数：快照的 .meta 加密，材质和贴图对不上编号，只能按文件名打分：槽位词、型号、
  换色编号（文件名里单独的数字）、所在目录。打分相同的候选记进报告，不静默猜。
- 材质用的着色器（SEN-C-454）：材质里着色器的编号按 Addressables 的 Shaders 组（或按参数名比对）对到
  shadergraph，读出透明、双面、镂空、边光、ORM（materials.classify）。要 ORM 的材质改用 T_*_ORM 贴图；
  转不了的效果记进每件的结果（material_status / material_notes），材质按主着色器的参数转。

产物落在 assets/avatar/packs/<包>/：源文件、部件 .res、缩略图和这一包的部件清单。这些目录不进
任何安装包（tools/android/dynamic_farm_export.py 的 ON_DEMAND），由按需资源包下发。
"""
import json
import re
from pathlib import Path

import naming
import parts
import particles
import unity_yaml
import materials

CHAR = "Assets/_Gensen/Characters"
PACKS_DIR = "assets/avatar/packs"
# 第四批（SEN-C-460）：顶点飘动、扭动用的噪声。Unity 那张所有 WPO 材质共用、快照里认不出文件，用基础包里自制的。
FX_NOISE = "res://modules/avatar/shaders/wpo_noise.png"
# 第四批着色器要的几张贴图（materials.fx_params 的 fx_textures 用途）按文件名找：T_<…>_M 是飘动或流光遮罩，_E 是
# 自发光，_ORME 是水晶的 ORM + 发光遮罩，背面底色是另一张 _D；skin45 的星星就叫 staralpha / substar，skin46 转动的
# 两颗星是 _M1、_M2。
FX_TEXTURE_FILES = {
    "wpo_mask": r"^T_.*_M\d*( \d+)?\.png$",
    "emissive": r"^T_.*_E( \d+)?\.png$",
    "emissive_mask": r"^T_.*_M\d*( \d+)?\.png$",
    "orme": r"^T_.*_ORME( \d+)?\.png$",
    "mask": r"^T_.*_M\d*( \d+)?\.png$",
    "back": r"^T_.*_D( \d+)?\.(png|tga|jpg)$",
    "star": r"^staralpha\.png$",
    "star_dissolve": r"^substar\.png$",
    "star_spin": r"^T_.*_M1\.png$",
    "star_spin2": r"^T_.*_M2\.png$",
}
# skin29、skin30 的飘动遮罩是时间戳命名的图（20250305-141949.png 这种），按 _M 找不到时用目录里唯一的这种图。
STAMP_IMAGE = r"^\d{8}-\d{6}\.(png|jpg)$"

# 槽位词 → 文件名里可能的写法，越具体越靠前；第一个有命中的写法即停（hair 不能抢 hairHat 的）。
# 美术的拼写错误照收：colth（skin26）、sheos、packpack、shouderBag。
SLOT_WORDS = {
    "body": ("body",), "eyes": ("eyes", "eye"), "hairHat": ("hairHat", "hair"),
    "cloth": ("cloth", "colth"), "shoes": ("shoes", "sheos", "shoe"),
    "shoulderBag": ("shoulderBag", "shouderBag"), "messengerBag": ("messengerBag", "messagebag", "bag"),
    "pocketBag": ("pocketBag", "pocketBg", "pocket"), "backpack": ("backpack", "packpack"),
    "headset": ("headset",), "handleft": ("handleft",), "handright": ("handright",),
    "mask": ("mask",), "glass": ("glasses", "glass"),
}
# 蒙皮模型里各槽位网格的名字（大小写不论）：<槽位>、<槽位>_mod（skin02），肩包是 shouderBag，
# skin26 的衣服是 colth。
MESH_NAMES = {"shoulderBag": ("shoulderBag", "shouderBag"), "cloth": ("cloth", "colth")}


def fbx_mesh_names(path: Path) -> list:
    """二进制 FBX 里类型为 Mesh 的 Model 节点名。只读文件头和节点名字符串，不解析几何。"""
    data = Path(path).read_bytes()
    if not data.startswith(b"Kaydara FBX Binary"):
        return []
    out = set()
    for m in re.finditer(rb"([\x20-\x7e]{1,64})\x00\x01Model", data):
        if b"Mesh" in data[m.end():m.end() + 40]:
            out.add(m.group(1).decode("ascii"))
    return sorted(out)


def fbx_info(path: Path) -> dict:
    """二进制 FBX 里的网格名、骨骼名（LimbNode）、有没有蒙皮（Cluster）和动画曲线（SEN-C-456）。只读节点名字符串。"""
    data = Path(path).read_bytes()
    info = {"meshes": set(), "limbs": set(), "skinned": False, "animated": False}
    if not data.startswith(b"Kaydara FBX Binary"):
        return info
    for m in re.finditer(rb"([\x20-\x7e]{1,64})\x00\x01Model", data):
        tail = data[m.end():m.end() + 40]
        if b"LimbNode" in tail[:16]:
            info["limbs"].add(m.group(1).decode("ascii"))
        elif b"Mesh" in tail:
            info["meshes"].add(m.group(1).decode("ascii"))
    info["skinned"] = re.search(rb"\x00\x01SubDeformer.{1,8}Cluster", data, re.S) is not None
    info["animated"] = re.search(rb"\x00\x01AnimCurve(?!Node)", data) is not None
    info["materials"] = len(re.findall(rb"[\x20-\x7e]{1,64}\x00\x01Material", data))
    return info


def prefab_has_animator(text: str) -> bool:
    """预制体上挂了带控制器的 Animator（自带骨骼挂件靠它循环播待机动画），或者改了嵌套模型 Animator 的控制器。"""
    return re.search(r"^Animator:\n(?:  .*\n)*?  m_Controller: \{fileID: [1-9]", text, re.M) is not None or \
        re.search(r"propertyPath: m_Controller\n\s+value: .*\n\s+objectReference: \{fileID: [1-9]", text) is not None


def prefab_names(text: str) -> list:
    """预制体里嵌套模型实例改过的名字（m_Name），如 SM_backpack49 预制体里嵌着的 SK_backpack49。"""
    return re.findall(r"propertyPath: m_Name\n\s+value: (.+)", text)


def prefab_object_ids(text: str) -> set:
    """预制体里能被外部 fileID 指到的对象编号：自身文档的编号，加上嵌套实例按
    “实例编号 XOR 源对象编号”算出的编号（SEN-C-428 第 0 节）。"""
    out = {int(x) for x in re.findall(r"^--- !u!\d+ &(-?\d+)", text, re.M)}
    insts = [int(x) for x in re.findall(r"^--- !u!1001 &(-?\d+)", text, re.M)]
    srcs = {int(x) for x in re.findall(r"fileID: (-?\d+), guid: [0-9a-f]{32}", text)}
    for p in insts:
        for s in srcs:
            out.add((p ^ s) & 0x7FFFFFFFFFFFFFFF)
    return {x & 0x7FFFFFFFFFFFFFFF for x in out}


def ref(mb: dict, key: str) -> dict:
    """部件定义里的对象引用（{fileID, guid, type}），缺了或是 {fileID: 0} 时返回 {}。"""
    v = mb.get(key)
    return v if isinstance(v, dict) and v.get("fileID") not in (0, None) else {}


def variant_of(part_name: str):
    """(型号部分, 换色编号)：hairHat12_2 → ("hairHat12", 2)，cloth25 → ("cloth25", 0)。"""
    m = re.match(r"^(.*?)_(\d+)$", part_name)
    return (m.group(1), int(m.group(2))) if m else (part_name, 0)


def model_number(base: str):
    """型号里的数字（去前导零）：hairHat09 → "9"，cloth0 → "0"，hairHatGirl → None。"""
    m = re.search(r"(\d+)$", base)
    return str(int(m.group(1))) if m else None


def _words(slot: str, part_name: str) -> tuple:
    return SLOT_WORDS.get(slot, (re.match(r"[a-zA-Z]+", part_name).group(0),))


def _name_tokens(stem: str):
    """文件名去掉 T_/M_ 前缀和末尾 Unity 重名后缀（“ 1”）后，按 _ - 空格切开。
    返回 (切出的词, 是否带重名后缀)。"""
    dup = re.search(r" \d+$", stem) is not None
    stem = re.sub(r" \d+$", "", stem)
    stem = re.sub(r"^[TM]_", "", stem, flags=re.I)
    return [t for t in re.split(r"[_\- ]+", stem) if t], dup


def score_file(path: Path, words: tuple, base: str, variant: int, pak: Path):
    """候选贴图/材质对某件部件的得分（越大越好），None 表示不是这件的。按先后比较：

    1. 槽位词后面直接跟着型号（hairHat53、messengerBag18、headset01）时，型号相同的优先（skin42 一包
       两顶帽子靠它分开）；美术也有写错型号的（skin103 的 cloth104 贴图叫 cloth105），所以不排除；
    2. 文件名里单独的数字当换色编号：原色件（变体 0）不能带；变体带上自己的编号最好，名字里没有编号
       但文件在这个变体的目录里次之，其余不算；
    3. 所在目录：型号对应的目录（skin03_1、glass2_3、hairHat06）好过包名对应的目录（skin03 包里
       cloth0_1 的贴图在 skin00_1，不在 skin03_1）；
    4. 槽位词的写法越靠前越好（hairHat 好过 hair）；
    5. 不带 Unity 重名后缀（“ 1”）的、名字短的优先。"""
    toks, dup = _name_tokens(path.stem)
    low = [t.lower() for t in toks]
    hits = [(k, t) for t in low for k, w in enumerate(words) if t.startswith(w.lower())
            and (t == w.lower() or t[len(w):].isdigit())]
    if not hits:
        return None
    num = model_number(base)
    model_ok = not any(t[len(words[k]):].isdigit() and num is not None and str(int(t[len(words[k]):])) != num
                       for k, t in hits)
    numbers = {int(t) for t in toks if t.isdigit()}
    model_dirs, pak_dir = _variant_dir_names(pak, base, variant)
    folder = path.parent.name.lower()
    grade = 2 if folder in model_dirs else 1 if folder == pak_dir else 0
    if variant == 0:
        if numbers:
            return None
        score = 2
    elif variant in numbers:
        score = 2
    elif not numbers and grade:
        score = 1
    else:
        return None
    return (model_ok, score, grade, -min(k for k, _ in hits), not dup, -len(path.name))


def _variant_dir_names(pak: Path, base: str, variant: int):
    """这件部件“理应”在的子目录名（小写）：(按型号的 {skinNN[_k], <词>NN[_k]}，按包名的 <包名>[_k])。
    型号数字补零与否都算。"""
    suffix = f"_{variant}" if variant else ""
    names = set()
    m = re.match(r"^([a-zA-Z]+)(\d+)$", base)
    if m:
        word, n = m.group(1).lower(), int(m.group(2))
        for w in {word, "skin"}:
            names |= {f"{w}{n}{suffix}", f"{w}{n:02d}{suffix}"}
    else:
        names.add(base.lower() + suffix)
    return names, pak.name.lower() + suffix


def pick(files: list, slot: str, part_name: str, pak: Path):
    """在候选文件里给部件挑一个。返回 (选中的路径或 None, 同分的其它候选)。"""
    base, variant = variant_of(part_name)
    words = _words(slot, part_name)
    scored = [(score_file(f, words, base, variant, pak), f) for f in files]
    scored = [(sc, f) for sc, f in scored if sc is not None]
    if not scored:
        return None, []
    scored.sort(key=lambda x: (x[0], str(x[1])), reverse=True)
    best = scored[0][0]
    return scored[0][1], [f for sc, f in scored[1:] if sc == best]


class Batch:
    """一次整批转换用到的快照索引：部件定义、各包的模型/贴图/材质/预制体。"""

    def __init__(self, unity_root: Path, overrides: dict, groups_dirs=(), fx: bool = False, extra_roots=()):
        self.root = Path(unity_root)
        self.char = self.root / CHAR
        self.overrides = overrides or {}
        # 第四批（SEN-C-460，批次清单写 "fx": true）：各包自带着色器、水晶、粒子特效。前三批不开，结果和以前一样。
        self.fx = fx
        # 着色器编号 → shadergraph：快照自带的 Addressables 组（有的话）、另给的组目录、overrides 的 "_shaders"。
        own = self.root / "Assets/AddressableAssetsData/AssetGroups"
        self.shaders = materials.ShaderIndex(self.root, ([own] if own.is_dir() else []) + list(groups_dirs),
                                             pinned=self.overrides.get("_shaders"), char_rel=CHAR, embedded=fx,
                                             extra_roots=extra_roots if fx else ())
        self.pending = set((self.overrides.get("_pending") or {}).keys())
        self._mesh_names = {}
        self._fbx_info = {}
        self._prefab_index = None
        self._base_guids = None
        self._mesh_users = None

    # ---- 索引 ----
    def pak_dir(self, name: str) -> Path:
        if name == "BaseCharacter":
            return self.char / "BaseCharacter"
        for p in (self.char / "AvatarPaks" / name, self.char / name):
            if p.is_dir():
                return p
        raise FileNotFoundError(f"快照里没有目录 {name}")

    def assets(self, pak: Path) -> list:
        return sorted(p for p in pak.rglob("ap_*.asset"))

    def files(self, pak: Path, pattern: str) -> list:
        rx = re.compile(pattern, re.I)
        return sorted(p for p in pak.rglob("*") if p.is_file() and rx.match(p.name))

    def mesh_names(self, fbx: Path) -> list:
        if fbx not in self._mesh_names:
            self._mesh_names[fbx] = fbx_mesh_names(fbx)
        return self._mesh_names[fbx]

    def fbx_info(self, fbx: Path) -> dict:
        if fbx not in self._fbx_info:
            self._fbx_info[fbx] = fbx_info(fbx)
        return self._fbx_info[fbx]

    def prefab_index(self) -> dict:
        if self._prefab_index is None:
            idx = {}
            for p in sorted(self.char.rglob("*.prefab")):
                for i in prefab_object_ids(p.read_text(encoding="utf-8", errors="replace")):
                    idx.setdefault(i, []).append(p)
            self._prefab_index = idx
        return self._prefab_index

    def part_dir(self, pak: Path, part_name: str) -> Path:
        """找贴图和材质的范围。按类别放的配饰包（hairHat、messengerBag…）每个型号一个子目录，
        换色件也在里面（hairHat6_2 → hairHat/hairHat06），只在这个子目录里找，免得拿到别的型号的
        同号变体；套装包（skin*）的变体分在 <包>_<k> 目录里，整包都找。"""
        if pak.name.lower().startswith("skin"):
            return pak
        norm = lambda s: re.sub(r"\d+", lambda d: str(int(d.group(0))), s.lower())
        base = norm(variant_of(part_name)[0])
        return next((d for d in sorted(pak.iterdir()) if d.is_dir() and norm(d.name) == base), pak)

    def rel(self, p: Path) -> str:
        return Path(p).relative_to(self.root).as_posix()

    # ---- 模型 ----
    def base_mesh_guids(self) -> set:
        """基础部件（BaseParts）蒙皮件的模型编号：都是 BaseCharacter/Models/SK_DtBase.fbx。
        skin03 里 cloth0_1 这类基础角色换色件和它们同一个编号。"""
        if self._base_guids is not None:
            return self._base_guids
        out = set()
        for ap in sorted((self.char / "BaseCharacter/BaseParts").glob("ap_*.asset")):
            guid = ref(unity_yaml.load_monobehaviour(ap) or {}, "mesh").get("guid")
            if guid:
                out.add(str(guid))
        self._base_guids = out
        return out

    def mesh_home(self, guid: str, pak: Path) -> Path:
        """模型编号所属的包：本包里有这个编号的原色件就是本包；没有、而别的包里有，就是那个包
        （配饰包 messengerBag 里的 messengerBag2_1～2_4 是 skin06 那件斜挎包的换色，模型在 skin06）。"""
        if self._mesh_users is None:
            self._mesh_users = {}
            for root in (self.char / "AvatarPaks", self.char / "BaseCharacter"):
                for ap in sorted(root.rglob("ap_*.asset")):
                    mb = unity_yaml.load_monobehaviour(ap) or {}
                    g = ref(mb, "mesh").get("guid")
                    if g:
                        top = ap.relative_to(root).parts[0] if root.name == "AvatarPaks" else "."
                        self._mesh_users.setdefault(str(g), []).append(
                            (root / top if top != "." else root, variant_of(str(mb.get("partName") or ""))[1]))
        users = self._mesh_users.get(guid, [])
        if any(p == pak and v == 0 for p, v in users):
            return pak
        homes = sorted({p for p, v in users if v == 0 and p != pak})
        return homes[0] if len(homes) == 1 else pak

    def mesh_fbx(self, pak: Path, guid: str, group: list):
        """同一 mesh guid 的蒙皮件（group：[(部件定义, 槽位, 部件名)]）共用的模型。基础角色的编号直接对
        SK_DtBase.fbx；其余在包里找含有这组部件全部网格的 FBX。网格名是槽位名，或者槽位名加 _mod
        （skin02）或型号（messengerBag 包里每件一个模型，网格叫 messengerBag18）。有几个模型都含时，
        依次取：文件名是这件的型号（messengerBag18.fbx）、文件名带包名、网格最少（专门为这些部件做的）。
        返回 (FBX, {部件定义: 网格名}) 或 (None, 原因)。"""
        if guid in self.base_mesh_guids():
            pool = [self.char / "BaseCharacter/Models/SK_DtBase.fbx"]
        else:
            pool = self.files(pak, r".*\.fbx$")
        fits = []
        for fbx in pool:
            names = self.mesh_names(fbx)
            chosen = {}
            for ap, slot, part_name in group:
                base = variant_of(part_name)[0].lower()
                ok = [n for c in MESH_NAMES.get(slot, (slot,)) for n in names
                      if n.lower() in (c.lower(), c.lower() + "_mod", base)]
                if not ok:
                    break
                chosen[ap] = ok[0]
            else:
                fits.append((fbx, chosen))
        if not fits:
            return None, "包里没有含这些网格的模型"
        norm = lambda s: re.sub(r"\d+", lambda d: str(int(d.group(0))), s.lower())
        bases = {norm(variant_of(n)[0]) for _, _, n in group}
        rank = lambda f: (not bases & {norm(re.sub(r"^S[KM]_", "", f[0].stem))}, norm(pak.name) not in norm(f[0].stem),
                          len(self.mesh_names(f[0])), str(f[0]))
        fits.sort(key=rank)
        if len(fits) > 1 and rank(fits[0])[:3] == rank(fits[1])[:3]:
            return None, "多个模型都含这些网格: " + ", ".join(self.rel(f[0]) for f in fits)
        return fits[0]

    def socket_prefab(self, pak: Path, mb: dict):
        """socketPrefab 反查到的预制体，反查不到或反查到几个时 None。"""
        fid = int(ref(mb, "socketPrefab").get("fileID", 0)) & 0x7FFFFFFFFFFFFFFF
        hits = self.prefab_index().get(fid, []) if fid else []
        same = sorted(set(h for h in hits if pak in h.parents) or set(hits))
        return same[0] if len(same) == 1 else None   # 一个预制体的变体们会共用源对象的编号，反查到几个时不认

    def socket_fbx(self, pak: Path, ap: Path, mb: dict, part_name: str):
        """挂点件的模型：socketPrefab 反查到的预制体同名 FBX（去掉 Variant/重名后缀），
        反查不到时按型号名在包里找。返回 (FBX, 预制体或 None) 或 (None, 原因)。"""
        prefab = self.socket_prefab(pak, mb)
        base, _ = variant_of(part_name)
        stems = []
        if prefab is not None:
            stems.append(re.sub(r"( Variant)?( \d+)?$", "", prefab.stem))
        stems += [f"SM_{base}", base, f"SK_{base}"]
        norm = lambda s: re.sub(r"\d+", lambda d: str(int(d.group(0))), s.lower())
        # 先看预制体所在目录，再看本包和基础角色模型，最后看所有包（配饰包 hairHat 的 hairHat50_1 等
        # 只有预制体和贴图，模型在 skin39）。
        local = self.files(pak, r".*\.fbx$") + self.files(self.char / "BaseCharacter/Models", r".*\.fbx$")
        pools = ([f for f in local if prefab is not None and f.parent == prefab.parent], local,
                 lambda: self.files(self.char / "AvatarPaks", r".*\.fbx$"))
        for stem in stems:
            for pool in pools:
                pool = pool() if callable(pool) else pool
                hit = [f for f in pool if norm(f.stem) == norm(stem)]
                if hit:
                    return hit[0], prefab
        return None, f"找不到模型（预制体 {self.rel(prefab) if prefab else '反查不到'}）"

    def rig(self, fbx: Path, prefab, part_name: str, ov: dict, pid: str, report: parts.Report):
        """自带骨骼和待机动画的挂件（SEN-C-456）。模型有蒙皮、或者预制体上有带控制器的 Animator 时才看，其余挂点件
        原样返回 (fbx, None)。返回 (模型, {"anim": 待机动画 FBX 或 None, "result": 结果, "notes": [...]})：

        - 模型：预制体里嵌着另一个有蒙皮的模型时用它（skin77 的 SM_backpack49 预制体删了静态网格、嵌着 SK_backpack49）。
        - 待机动画：控制器指向的动画在快照里只能按文件对（.meta 加密），所以在模型旁边找只有动画、没有网格的 FBX，
          动画里的骨骼全在模型里的优先，再看共有骨骼多少、文件名带不带型号和 idle；模型自己带动画曲线时用它自己。
          overrides.json 可用 "anim" 指定。打分相同的记进报告。
        - 结果："animated" 带骨架和待机动画转；"static" 没有可用的动画或骨架，按静态挂件转（和以前一样）。"""
        text = prefab.read_text(encoding="utf-8", errors="replace") if prefab else ""
        info = self.fbx_info(fbx)
        animator = prefab_has_animator(text)
        if not info["skinned"] and not animator:
            return fbx, None
        if ov.get("extra_models"):
            # 几个模型拼成的挂件（SEN-C-461，skin87 hairHat100）：各自的骨架对不到一段待机动画，按静态挂件转。
            return fbx, {"anim": None, "result": "static", "notes": ["overrides.json 指定了附带模型，按静态挂件转"]}
        notes = []
        norm = lambda s: re.sub(r"\d+", lambda d: str(int(d.group(0))), s.lower())
        if not info["skinned"] and "fbx" not in ov:
            dirs = {prefab.parent, fbx.parent} if prefab else {fbx.parent}
            pool = [f for d in sorted(dirs) for f in self.files(d, r".*\.fbx$") if f.parent == d]
            for name in prefab_names(text):
                hit = [f for f in pool if norm(f.stem) == norm(name.strip()) and self.fbx_info(f)["skinned"]]
                if hit:
                    notes.append(f"预制体里嵌的是 {hit[0].name}，用它（不用 {fbx.name}）")
                    fbx, info = hit[0], self.fbx_info(hit[0])
                    break
        if "ParticleSystem:" in text:
            notes.append("预制体上的粒子特效另做（见 fx.csv）" if self.fx else "预制体上的粒子特效不做（第四批）")
        if info["materials"] > 1 and "surfaces" not in ov:
            notes.append(f"模型有 {info['materials']} 个材质，管线一件只配一个")
        if not info["skinned"]:
            notes.append("模型没有蒙皮骨骼，待机动画不做，按静态挂件转")
            return fbx, {"anim": None, "result": "static", "notes": notes}
        if "anim" in ov:
            anim, ties = parts._resolve_override_path(ov["anim"], self.root), []
        else:
            anim, ties = self.pick_anim(fbx, prefab, part_name)
        if anim is None and info["animated"]:
            anim = fbx
            notes.append("模型自己带动画，用它")
        if ties:
            notes.append("待机动画同分: " + " / ".join(t.name for t in [anim] + ties))
            report.warn(f"{pid}: 待机动画同分 {anim.name} / " + " / ".join(t.name for t in ties))
        if anim is None:
            notes.append("找不到待机动画，按静态挂件转")
            report.warn(f"{pid}: 找不到待机动画，按静态挂件转")
            return fbx, {"anim": None, "result": "static", "notes": notes}
        missing = sorted(self.fbx_info(anim)["limbs"] - info["limbs"])
        if missing:
            notes.append("动画里有模型没有的骨骼，那几条轨道不播: " + ", ".join(missing))
        return fbx, {"anim": anim, "result": "animated", "notes": notes}

    def pick_anim(self, model: Path, prefab, part_name: str):
        """模型的待机动画：同目录（和预制体目录）里只有动画的 FBX。返回 (选中的或 None, 同分的其它候选)。"""
        limbs = self.fbx_info(model)["limbs"]
        dirs = sorted({model.parent} | ({prefab.parent} if prefab else set()))
        num = model_number(variant_of(part_name)[0])
        scored = []
        for f in (f for d in dirs for f in self.files(d, r".*\.fbx$") if f.parent == d and f != model):
            fi = self.fbx_info(f)
            shared = fi["limbs"] & limbs
            if fi["meshes"] or not fi["animated"] or not shared:
                continue
            numbers = {str(int(n)) for n in re.findall(r"\d+", f.stem)}
            scored.append(((not fi["limbs"] - limbs, len(shared), num in numbers, "idle" in f.stem.lower()), f))
        if not scored:
            return None, []
        scored.sort(key=lambda x: (x[0], -len(x[1].name), str(x[1])), reverse=True)
        best = scored[0][0]
        return scored[0][1], [f for sc, f in scored[1:] if sc == best]

    # ---- 配方 ----
    def recipes(self, pak_names: list, registry: naming.SlugRegistry, report: parts.Report, skip_guids=()):
        """返回 (配方列表, 每件的结果行)。skip_guids：已在内置清单里的部件编号，不重复转换。"""
        out, rows = [], []
        for name in pak_names:
            pak = self.pak_dir(name)
            pack = naming.slug(name)
            mesh_groups = {}
            items = []
            for ap in self.assets(pak):
                rel = self.rel(ap)
                mb = unity_yaml.load_monobehaviour(ap)
                row = {"pak": name, "asset": rel}
                rows.append(row)
                if rel in self.pending:
                    row["status"] = "pending"
                    continue
                if mb is None:
                    row.update(status="error", reason="YAML 解析失败")
                    report.error(f"{rel}: YAML 解析失败")
                    continue
                asset_ov = self.overrides.get(ap.stem, {})
                guid = str(mb.get("guid") or asset_ov.get("unity_guid") or "")
                row["unity_guid"] = guid
                if guid and guid in skip_guids:
                    row.update(status="builtin", id=skip_guids[guid])
                    continue
                part_name = str(asset_ov.get("part_name") or mb.get("partName") or "")
                try:
                    pid = registry.claim(naming.slug(part_name))
                    slot = naming.slot_name(int(mb.get("partType", -1)))
                except ValueError as e:
                    row.update(status="error", reason=str(e))
                    report.error(f"{rel}: {e}")
                    continue
                attach = "mesh" if int(mb.get("attachType", 0)) == 0 else "socket"
                row.update(id=pid, slot=slot, attach=attach)
                item = dict(ap=ap, mb=mb, pid=pid, slot=slot, attach=attach, part_name=part_name, guid=guid, row=row)
                items.append(item)
                if attach == "mesh":
                    mesh_groups.setdefault(str(ref(mb, "mesh").get("guid") or rel), []).append(item)
            for guid, group in mesh_groups.items():
                fbx, chosen = self.mesh_fbx(self.mesh_home(guid, pak), guid,
                                            [(i["ap"], i["slot"], i["part_name"]) for i in group])
                for i in group:
                    if fbx is None:
                        i["error"] = chosen
                    else:
                        i["fbx"], i["mesh_name"] = fbx, chosen[i["ap"]]
            for i in items:
                r = self._recipe(pak, pack, i, report)
                if r is not None:
                    out.append(r)
        return out, rows

    def _recipe(self, pak: Path, pack: str, i: dict, report: parts.Report):
        row, pid, slot = i["row"], i["pid"], i["slot"]
        ov = self.overrides.get(pid, {})
        path = lambda v: parts._resolve_override_path(v, self.root)
        prefab = None
        if "fbx" in ov:
            fbx = path(ov["fbx"])
        elif i["attach"] == "mesh":
            fbx = i.get("fbx")
        else:
            fbx, prefab = self.socket_fbx(pak, i["ap"], i["mb"], i["part_name"])
            if fbx is None:
                i["error"] = prefab
                prefab = None
                only = self.socket_prefab(pak, i["mb"]) if self.fx else None
                if only is not None and particles.has_particles(only):
                    return self._fx_only_recipe(pak, pack, i, only, report)
        if fbx is None:
            row.update(status="error", reason=i.get("error", "找不到模型"))
            report.error(f"{pid}: {row['reason']}")
            return None
        rig = None
        if i["attach"] == "socket":
            fbx, rig = self.rig(fbx, prefab, i["part_name"], ov, pid, report)
        search = path(ov["folder"]) if "folder" in ov else self.part_dir(pak, i["part_name"])
        textures = self.files(search, r"^T_.*_D( \d+)?\.(png|tga|jpg)$")
        if "albedo" in ov:
            albedo, ties = path(ov["albedo"]), []
        else:
            albedo, ties = pick(textures, slot, i["part_name"], pak)
        if albedo is None:
            row.update(status="error", reason="找不到颜色贴图")
            report.error(f"{pid}: 找不到颜色贴图（{self.rel(search)}）")
            return None
        ao, _ = pick(self.files(search, r"^T_.*_AO( \d+)?\.png$"), slot, i["part_name"], pak)
        if "material" in ov:   # 按文件名认不出材质的（M_headse10 这类拼写），在 overrides.json 里指定
            mat, mat_ties = path(ov["material"]), []
        else:
            mat, mat_ties = pick(self.files(search, r"^M_.*\.mat$"), slot, i["part_name"], pak)
        floats = materials.extract_floats(mat) if mat else {}
        if ties:
            report.warn(f"{pid}: 颜色贴图同分 {albedo.name} / " + " / ".join(t.name for t in ties))
        entry = {"albedo": albedo, "ao": ao, "floats": floats}
        shader = self._material_effects(entry, mat, search, slot, i["part_name"], pak, pid, report)
        if ov.get("blend"):
            # 一件部件只配一个材质：Unity 里另一块面（头盔面罩、灯泡）用的透明材质着色器在快照里认不出，或者配不上，
            # 但颜色贴图那一块的 A 通道就是半透明的，整件按透明画（不透明的地方 A=1，看起来一样）。看图后在
            # overrides.json 里指定，记成近似（SEN-C-455）。
            entry["blend"] = ov["blend"]
            shader = dict(shader, material_status="approx",
                          material_notes=shader["material_notes"] + [f"overrides.json 指定整件按 {ov['blend']} 画"])
            report.warn(f"{pid}: 近似：overrides.json 指定整件按 {ov['blend']} 画")
        if ov.get("double_sided"):
            # 着色器认不出、按主着色器单面画时，模型里朝外的面法线反了的（skin69 巫师帽正面看是空的，SEN-C-457），
            # 看图后在 overrides.json 指定双面，能转的记成近似。
            entry["double_sided"] = True
            status = "approx" if shader["material_status"] == "ok" else shader["material_status"]
            shader = dict(shader, material_status=status,
                          material_notes=shader["material_notes"] + ["overrides.json 指定双面"])
            report.warn(f"{pid}: overrides.json 指定双面")
        mats, extra, notes = self._more_materials(ov, entry, pak, slot, i["part_name"], pid, report)
        if notes:
            shader = dict(shader, material_notes=shader["material_notes"] + notes)
        if extra and (i["attach"] != "socket" or (rig or {}).get("anim")):
            row.update(status="error", reason="extra_models 只给静态挂件用")
            report.error(f"{pid}: overrides.json 的 extra_models 只给静态挂件用")
            return None
        recipe = {"id": pid, "slot": slot, "attach": i["attach"], "tier": 0, "pack": pack,
                  "unity_guid": i["guid"], "offset": None, "thumb_src": None, "fbx": fbx, "src_files": [],
                  "mesh_name": ov.get("mesh_name", i.get("mesh_name")) if i["attach"] == "mesh" else None,
                  "materials": mats}
        if extra:
            recipe["extra_models"] = extra
        if i["attach"] == "socket":
            mb = i["mb"]
            # 挂点骨骼认不准时（肩包挂点的父骨骼在快照里对不上，SEN-C-456 第 3 节），按原偏移会陷进身体的部件
            # （肩包两只小鸟，SEN-C-457）看图后在 overrides.json 用 "postion" 改写，写法同 ap_*.asset（Unity 坐标），报告里记一笔。
            pos = ov.get("postion", mb.get("postion", {}))
            if "postion" in ov:
                report.warn(f"{pid}: 挂点位置按 overrides.json 改成 {ov['postion']}（原 {mb.get('postion')}）")
            recipe["offset"] = parts._offset_to_godot(parts._v(pos), parts._v(mb.get("rotation", {})),
                                                      parts._v(mb.get("scale", {}), 1.0))
        if self.fx and prefab is not None and particles.has_particles(prefab):
            recipe["fx"] = self._fx(pak, prefab, pid, row, report)
        if rig is not None:
            row.update(rig=rig["result"], anim=self.rel(rig["anim"]) if rig["anim"] else None, rig_notes=rig["notes"])
            if rig["anim"]:
                # 自带骨骼和待机动画的挂件（SEN-C-456）：extract_parts.gd 保留模型的骨架和蒙皮，带上循环的待机动画。
                recipe.update(tier=1, rig=True, anim_fbx=rig["anim"])
        row.update(status="ok", fbx=self.rel(fbx), mesh_name=recipe["mesh_name"],
                   albedo=self.rel(albedo) if not str(albedo).startswith("res://") else str(albedo),
                   ao=self.rel(entry["ao"]) if entry["ao"] else None, material=self.rel(mat) if mat else None,
                   prefab=self.rel(prefab) if prefab else None,
                   albedo_ties=[self.rel(t) for t in ties], material_ties=[self.rel(t) for t in mat_ties], **shader)
        return recipe

    # ---- 多材质、组合模型（SEN-C-461） ----
    def _more_materials(self, ov: dict, entry: dict, pak: Path, slot: str, part_name: str, pid: str,
                        report: parts.Report):
        """overrides.json 看图后指定的另几块面和附带模型，返回 (材质列表, 附带模型列表或 None, 结果行说明)：

        - "surfaces"：按 Godot 导入后的面序，每块面一个材质，null 是这件按文件名认出的那个（entry）。Unity 部件定义里
          的材质编号对不上文件（.meta 加密），哪块面用哪个材质、哪张贴图要看图认。没写时整件只配 entry（同前三批）。
        - "extra_models"：Unity 预制体里还嵌着别的模型（skin87 的 hairHat100 预制体是头发加一圈水晶），每个
          {"fbx", "surfaces"} 跟着这件部件一起摆在 FBX 根的坐标系里，只给静态挂件用。

        每块面的写法 {"material", "albedo", "slot", "part_name", "blend", "double_sided"}：slot、part_name 用来按文件名找
        ORM 和效果贴图，缺省同这件部件。"""
        path = lambda v: parts._resolve_override_path(v, self.root)
        notes = []

        def surface(spec, label):
            if spec is None:
                return entry
            mat = path(spec["material"]) if spec.get("material") else None
            e = {"albedo": path(spec["albedo"]), "ao": None, "floats": materials.extract_floats(mat) if mat else {}}
            s, n = spec.get("slot", slot), spec.get("part_name", part_name)
            shader = self._material_effects(e, mat, self.part_dir(pak, n), s, n, pak, pid, report)
            if spec.get("blend"):
                e["blend"] = spec["blend"]
            if spec.get("double_sided"):
                e["double_sided"] = True
            notes.append(f"{label}按 overrides.json：{mat.name if mat else '没有材质'}、{Path(e['albedo']).name}"
                         f"（{shader['shader'] or '主着色器'}）")
            return e

        mats = [surface(s, f"第 {k} 块面") for k, s in enumerate(ov.get("surfaces") or [None])]
        extra = None
        if ov.get("extra_models"):
            extra = [{"fbx": path(m["fbx"]),
                      "materials": [surface(s, f"附带模型 {Path(m['fbx']).name} 第 {k} 块面")
                                    for k, s in enumerate(m["surfaces"])]}
                     for m in ov["extra_models"]]
        if ov.get("surfaces") or extra:
            report.warn(f"{pid}: 多材质按 overrides.json：" + "；".join(notes))
        return mats, extra, notes

    # ---- 粒子特效（SEN-C-460） ----
    def _fx(self, pak: Path, prefab: Path, pid: str, row: dict, report: parts.Report) -> dict:
        """挂件预制体上的粒子特效：particles.convert 的结果，贴图换成快照里的源文件路径（convert.py 拷进包里）。
        overrides.json 的 "_fx": {包目录: {发射器名或 "guid:<粒子材质编号>": {"mat", "texture", "mesh", "blend",
        "alpha_from_red"}}} 指定
        Unity 材质（读 _Color 和强度）和贴图；没指定的用自制柔光点。结果行记发射器数和说明（fx.csv）。"""
        path = lambda v: parts._resolve_override_path(v, self.root)
        mapping = {}
        for name, m in (self.overrides.get("_fx", {}).get(pak.name) or {}).items():
            if name.startswith("_"):
                continue
            d = {}
            if m.get("mat"):
                mat = materials.read_material(path(m["mat"]))
                c = mat["colors"].get("_Color", [1.0, 1.0, 1.0, 1.0])
                d["color"] = [c[0], c[1], c[2], 1.0]
                d["intensity"] = next((mat["floats"][k] for k in ("_Color_Intensity", "_ColorIntensity", "_EmissiveIntensity")
                                       if k in mat["floats"]), 1.0)
                # 混合方式、颜色和透明度取贴图哪里：按材质用的着色器读（S_A_Tex_Add 叠加、粒子颜色乘两次；bubble 只拿贴图 R
                # 当透明度），认不出着色器时按叠加、贴图 A。
                res = self.shaders.resolve(mat["shader"]) if mat["shader"] else {"graphs": []}
                if len(res["graphs"]) == 1:
                    d.update(materials.particle_draw(res["graphs"][0]), shader=res["graphs"][0].name)
            d.update({k: v for k, v in m.items() if k in ("blend", "alpha_from_red", "color_from_texture",
                                                          "vertex_color_power")})
            for k in ("texture", "mesh"):
                if m.get(k):
                    d[k] = path(m[k])
            mapping[name] = d
        fx = particles.convert(prefab, mapping)
        fx["prefab"] = self.rel(prefab)
        notes = sorted({n for e in fx["emitters"] for n in e["notes"]})
        row.update(fx=len(fx["emitters"]), fx_prefab=self.rel(prefab), fx_notes=notes)
        report.warn(f"{pid}: 粒子特效 {len(fx['emitters'])} 个发射器（{self.rel(prefab)}），近似：" + "；".join(notes))
        return fx

    def _fx_only_recipe(self, pak: Path, pack: str, i: dict, prefab: Path, report: parts.Report) -> dict:
        """只有粒子、没有模型的挂件（skin29 pocketBag2、skin30 pocketBag3）：部件场景里只放粒子。"""
        row, pid, mb = i["row"], i["pid"], i["mb"]
        ov = self.overrides.get(pid, {})
        pos = ov.get("postion", mb.get("postion", {}))
        recipe = {"id": pid, "slot": i["slot"], "attach": "socket", "tier": 0, "pack": pack, "unity_guid": i["guid"],
                  "offset": parts._offset_to_godot(parts._v(pos), parts._v(mb.get("rotation", {})),
                                                   parts._v(mb.get("scale", {}), 1.0)),
                  "thumb_src": None, "fbx": None, "src_files": [], "mesh_name": None, "materials": []}
        recipe["fx"] = self._fx(pak, prefab, pid, row, report)
        row.update(status="ok", fbx=None, prefab=self.rel(prefab), material_status="fx_only",
                   material_notes=["只有粒子特效，没有模型"])
        return recipe

    def _material_effects(self, entry: dict, mat, search: Path, slot: str, part_name: str, pak: Path, pid: str,
                          report: parts.Report) -> dict:
        """按材质的着色器给配方里的材质加上透明、双面、边光、ORM（materials.classify），返回这件结果行要记的
        shader / material_status / material_notes。没找到材质文件的按主着色器的默认参数（和以前一样）。"""
        if mat is None:
            return {"shader": None, "material_status": "no_material", "material_notes": ["没找到材质文件，按默认参数"]}
        c = materials.classify(self.shaders, mat, fx=self.fx)
        params, notes, status = dict(c["params"]), list(c["notes"]), c["status"]
        roles = params.pop("fx_textures", {})
        if roles:
            status = self._fx_textures(entry, params, roles, mat, search, slot, part_name, pak, notes, status)
        if params.pop("needs_orm", False):
            orm, _ = pick(self.files(search, r"^T_.*_ORM[EA]?( \d+)?\.(png|tga)$"), slot, part_name, pak)
            if orm is None:
                # 没有 ORM 贴图就不做贴图驱动的那几样（遮蔽、粗糙、金属、发光遮罩），只留颜色和正反面。
                params.pop("flags", None)
                params["floats"] = {k: v for k, v in params.get("floats", {}).items()
                                    if k not in ("occlusion_strength", "ao_strength", "mask_emission", "metallic")}
                notes.append("找不到 ORM 贴图，遮蔽、粗糙、金属和发光遮罩不做")
                status = "approx" if status == "ok" else status
            else:
                entry["ao"] = orm
        if params.get("shader") == "crystal":
            entry["floats"] = {}   # 水晶着色器没有主着色器那几个参数
        entry["floats"] = {**entry["floats"], **params.pop("floats", {})}
        entry.update(params)
        if status != "ok":
            report.warn(f"{pid}: 材质 {mat.name}（{c['shader']}）" + ("转不了：" if status == "unsupported" else "近似：")
                        + "；".join(notes))
        return {"shader": c["shader"], "material_status": status, "material_notes": notes}

    def _fx_textures(self, entry: dict, params: dict, roles: dict, mat: Path, search: Path, slot: str, part_name: str,
                     pak: Path, notes: list, status: str) -> str:
        """第四批着色器要的贴图（SEN-C-460）：用途 → 文件，放进 entry["fx_textures"]（uniform 名 → 路径）。材质里贴图的
        编号对不上文件（.meta 加密），按 FX_TEXTURE_FILES 的文件名找，找不到的效果关掉；按文件名猜的都记成近似。"""
        found = {}
        for uniform, role in sorted(roles.items()):
            if role == "noise":
                found[uniform] = FX_NOISE
                if "wpo_noise.png" not in "".join(notes):
                    notes.append("飘动、扭动的噪声贴图认不出是哪张，用自制的 wpo_noise.png")
                continue
            files = self.files(search, FX_TEXTURE_FILES[role])
            if role == "back":
                files = [f for f in files if f != entry["albedo"]]
            hit, _ = pick(files, slot, part_name, pak)
            if hit is None and len(files) == 1:
                hit = files[0]
            if hit is None and role == "wpo_mask":
                stamps = self.files(mat.parent, STAMP_IMAGE)
                hit = stamps[0] if len(stamps) == 1 else None
            if hit is None:
                _fx_drop(params, uniform)
                notes.append(f"找不到 {uniform} 的贴图，这个效果不做")
            else:
                found[uniform] = hit
        if any(not str(v).startswith("res://") for v in found.values()):
            notes.append("效果贴图按文件名认：" + "、".join(f"{k}={Path(v).name}" for k, v in sorted(found.items())
                                                        if not str(v).startswith("res://")))
            status = "approx" if status == "ok" else status
        if found:
            entry["fx_textures"] = found
        return status


def _fx_drop(params: dict, uniform: str) -> None:
    """找不到贴图时把用它的效果关掉（强度清零或去掉开关）。"""
    off = {"wpo_mask_tex": ("wpo_intensity",), "emission_tex": ("emission_tex_strength",),
           "star_tex": ("star_strength",), "star_dissolve_tex": ("star_strength",),
           "star_spin_tex": ("star_spin_strength",), "star_spin_tex2": (), "mask_tex": (),
           "back_tex": (), "emission_mask_tex": (), "orme_tex": ()}
    for k in off.get(uniform, ()):
        params.get("floats", {}).pop(k, None)
    if uniform == "mask_tex":
        params.get("colors", {}).pop("mask_color", None)
    if uniform == "back_tex":
        params.get("flags", {}).pop("use_back_tex", None)


def load_batch(path) -> dict:
    """批次清单：{"version": 1, "name": 批次名, "dirs": [Unity 目录名…]}，第四批起可加 "fx": true（SEN-C-460）。"""
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    if data.get("version") != 1 or not isinstance(data.get("dirs"), list) or not data["dirs"]:
        raise ValueError(f"批次清单格式不对: {path}")
    return data
