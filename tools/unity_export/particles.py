"""挂件预制体上的 Unity 粒子特效 → Godot GPUParticles3D 的描述（SEN-C-460，第四批）。

Unity 的 ParticleSystem 不能直接用，这里把每个发射器的常用模块读出来，换成 Godot ParticleProcessMaterial 的参数
（extract_parts.gd 的 build_particles 照着搭节点），对不上的模块写进 notes。换算规则：

- 坐标：Unity 左手系，位置 x 取反、旋转四元数 y、z 取反（同 parts._offset_to_godot）；Unity 的发射方向是形状的 +Z。
- 数量：Godot 一个发射器的粒子数是固定的、匀速发射，amount = 每秒发射数 × 最长寿命（加上爆发数），不超过 Unity 的上限。
  只有爆发、不循环的是 one_shot，爆发的 explosiveness 是 1。
- 大小、速度：按缩放方式（scalingMode：0 整条层级、1 只看自己、2 只缩放形状）乘上节点缩放，节点本身不带缩放。
- 形状：球、半球 → 球（速度用 radial_velocity 向外）；锥 → 圆环 + 锥角；盒 → 盒；圆 → 圆环，在 XY 平面里向外。
- 随寿命变化的大小、颜色 → 曲线贴图和渐变；旋转速度、序列帧、噪声（turbulence）、力（加进重力）、限速（阻尼）照近似换。
- 发射器的材质和贴图：快照里 .meta 加密，材质编号对不上文件，overrides.json 的 "_fx" 按包、粒子材质编号或发射器名字
  （去掉 “ (1)”）指定 Unity 材质和贴图；没指定的用基础包里自制的柔光点 fx_dot.png，记成近似。
"""
import math
import re
from pathlib import Path

import yaml

FX_DOT = "res://modules/avatar/shaders/fx_dot.png"
# 形状类型（ParticleSystemShapeType）
SPHERE, HEMISPHERE, CONE, BOX, CONE_VOLUME, CIRCLE = 0, 2, 4, 5, 8, 10
ROOT_TRANSFORM = -8679921383154817045   # FBX 模型实例根节点 Transform 的 fileID（Unity 固定值）
UNSUPPORTED_MODULES = {"TrailModule": "拖尾", "LightsModule": "光源", "CollisionModule": "碰撞",
                       "CustomDataModule": "自定义数据", "ExternalForcesModule": "外力",
                       "ColorBySpeedModule": "随速度变色", "SizeBySpeedModule": "随速度变大小",
                       "RotationBySpeedModule": "随速度旋转", "TriggerModule": "触发",
                       "LifetimeByEmitterSpeedModule": "随发射器速度改寿命"}


def prefab_documents(path) -> dict:
    """预制体里每个文档：{fileID: (类编号, 内容, 是否 stripped)}。"""
    text = Path(path).read_text(encoding="utf-8", errors="replace")
    text = "\n".join(l for l in text.splitlines() if not l.startswith("%"))
    parts = re.split(r"^--- !u!(\d+) &(-?\d+)( stripped)?.*$", text, flags=re.M)
    out = {}
    for i in range(1, len(parts), 4):
        try:
            doc = yaml.safe_load(parts[i + 3])
        except yaml.YAMLError:
            doc = None
        out[int(parts[i + 1])] = (int(parts[i]), doc if isinstance(doc, dict) else {}, bool(parts[i + 2]))
    return out


def has_particles(path) -> bool:
    return "ParticleSystem:" in Path(path).read_text(encoding="utf-8", errors="replace")


# ---- 曲线、渐变 ----

def curve_points(curve: dict) -> list:
    keys = [k for k in (curve or {}).get("m_Curve", []) or [] if isinstance(k, dict)]
    return sorted(((float(k.get("time", 0.0)), float(k.get("value", 0.0)), float(k.get("outSlope", 0.0) or 0.0),
                    float(k.get("inSlope", 0.0) or 0.0)) for k in keys), key=lambda k: k[0])


def eval_curve(curve: dict, t: float) -> float:
    """Unity AnimationCurve 在 t 的值（Hermite，切线取存下的斜率）。"""
    keys = curve_points(curve)
    if not keys:
        return 1.0
    if t <= keys[0][0]:
        return keys[0][1]
    for (t0, v0, o0, _), (t1, v1, _, i1) in zip(keys, keys[1:]):
        if t <= t1:
            dt = t1 - t0
            if dt <= 0:
                return v1
            s = (t - t0) / dt
            if not all(map(math.isfinite, (o0, i1))):
                return v0
            h00, h10, h01, h11 = 2 * s ** 3 - 3 * s ** 2 + 1, s ** 3 - 2 * s ** 2 + s, -2 * s ** 3 + 3 * s ** 2, s ** 3 - s ** 2
            return h00 * v0 + h10 * dt * o0 + h01 * v1 + h11 * dt * i1
    return keys[-1][1]


def min_max(c) -> tuple:
    """MinMaxCurve 的取值范围 (最小, 最大)。曲线取曲线的最小、最大值乘 scalar。"""
    if not isinstance(c, dict):
        v = float(c or 0.0)
        return v, v
    state = int(c.get("minMaxState", 0))
    s, ms = float(c.get("scalar", 0.0)), float(c.get("minScalar", 0.0))
    if state == 0:
        return s, s
    if state == 3:
        return min(ms, s), max(ms, s)
    vals = [eval_curve(c.get("maxCurve"), i / 16) * s for i in range(17)]
    if state == 2:
        vals += [eval_curve(c.get("minCurve"), i / 16) * s for i in range(17)]
    return min(vals), max(vals)


def over_life(c, samples=8):
    """随寿命变化的 MinMaxCurve → [[t, 值]]（两条曲线时取中间），常数时 None。"""
    if not isinstance(c, dict) or int(c.get("minMaxState", 0)) in (0, 3):
        return None
    s = float(c.get("scalar", 1.0))
    pts = []
    for i in range(samples + 1):
        t = i / samples
        v = eval_curve(c.get("maxCurve"), t)
        if int(c.get("minMaxState")) == 2:
            v = (v + eval_curve(c.get("minCurve"), t)) / 2
        pts.append([round(t, 4), round(v * s, 5)])
    return pts


def gradient_points(g: dict) -> list:
    """Unity Gradient → [[t, r, g, b, a]]，颜色键和透明度键合并后在每个键的时刻取值。"""
    g = g or {}
    nc, na = int(g.get("m_NumColorKeys", 2)), int(g.get("m_NumAlphaKeys", 2))
    ck = [(g.get(f"ctime{i}", 0) / 65535, g.get(f"key{i}", {})) for i in range(nc)]
    ak = [(g.get(f"atime{i}", 0) / 65535, float(g.get(f"key{i}", {}).get("a", 1.0))) for i in range(na)]
    times = sorted({round(t, 4) for t, _ in ck} | {round(t, 4) for t, _ in ak})

    def lerp_keys(keys, t, get):
        keys = sorted(keys, key=lambda k: k[0])
        if t <= keys[0][0]:
            return get(keys[0][1])
        for (t0, a), (t1, b) in zip(keys, keys[1:]):
            if t <= t1:
                s = 0.0 if t1 == t0 else (t - t0) / (t1 - t0)
                va, vb = get(a), get(b)
                return [x + (y - x) * s for x, y in zip(va, vb)] if isinstance(va, list) else va + (vb - va) * s
        return get(keys[-1][1])
    out = []
    for t in times:
        rgb = lerp_keys(ck, t, lambda k: [float(k.get(c, 1.0)) for c in "rgb"])
        a = lerp_keys(ak, t, lambda v: v)
        out.append([t] + [round(x, 4) for x in rgb] + [round(a, 4)])
    return out


def start_color(c: dict) -> dict:
    """MinMaxGradient 的初始颜色：{"color": [r,g,b,a]} 或 {"random": [[t,r,g,b,a]...]}（两色之间随机、渐变里随机）。"""
    state = int((c or {}).get("minMaxState", 0))
    col = lambda d: [float((d or {}).get(k, 1.0)) for k in "rgba"]
    if state == 0:
        return {"color": col(c.get("maxColor"))}
    if state == 2:
        return {"random": [[0.0] + col(c.get("minColor")), [1.0] + col(c.get("maxColor"))]}
    return {"random": gradient_points(c.get("maxGradient"))}


# ---- 变换 ----

def quat_from_euler_zxy(e: dict) -> tuple:
    """Unity 欧拉角（度，按 Z、X、Y 的顺序转）→ 四元数 (x, y, z, w)。"""
    hx, hy, hz = (math.radians(float((e or {}).get(k, 0.0))) / 2 for k in "xyz")
    cx, sx, cy, sy, cz, sz = math.cos(hx), math.sin(hx), math.cos(hy), math.sin(hy), math.cos(hz), math.sin(hz)
    qx = (sx, 0.0, 0.0, cx)
    qy = (0.0, sy, 0.0, cy)
    qz = (0.0, 0.0, sz, cz)
    return qmul(qmul(qy, qx), qz)


def qmul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz)


def qrot(q, v):
    x, y, z, w = q
    vx, vy, vz = v
    tx, ty, tz = 2 * (y * vz - z * vy), 2 * (z * vx - x * vz), 2 * (x * vy - y * vx)
    return (vx + w * tx + y * tz - z * ty, vy + w * ty + z * tx - x * tz, vz + w * tz + x * ty - y * tx)


def world_transform(docs: dict, go_id: int):
    """GameObject 在预制体根（FBX 模型根）坐标系里的 (位置, 旋转, 缩放)，Unity 坐标。父节点是嵌套模型里的别的节点时
    取不到它的变换，记一条说明、按根算。"""
    tr = next((d["Transform"] for fid, (cls, d, _) in docs.items() if cls == 4 and d.get("Transform", {})
               .get("m_GameObject", {}).get("fileID") == go_id), None)
    pos, rot, scl = (0.0, 0.0, 0.0), (0.0, 0.0, 0.0, 1.0), (1.0, 1.0, 1.0)
    note = None
    while tr is not None:
        p = tr.get("m_LocalPosition", {}) or {}
        r = tr.get("m_LocalRotation", {}) or {}
        s = tr.get("m_LocalScale", {}) or {}
        lp = tuple(float(p.get(k, 0.0)) for k in "xyz")
        lr = tuple(float(r.get(k, 0.0 if k != "w" else 1.0)) for k in "xyzw")
        ls = tuple(float(s.get(k, 1.0)) for k in "xyz")
        # 子节点的 (pos, rot, scl) 套进父节点：pos' = lp + lr·(ls ∘ pos)
        pos = tuple(a + b for a, b in zip(lp, qrot(lr, tuple(x * y for x, y in zip(ls, pos)))))
        rot = qmul(lr, rot)
        scl = tuple(x * y for x, y in zip(ls, scl))
        father = int((tr.get("m_Father") or {}).get("fileID", 0))
        if not father:
            break
        cls, d, stripped = docs.get(father, (0, {}, False))
        if stripped:
            t = d.get("Transform") or {}
            src = int((t.get("m_CorrespondingSourceObject") or {}).get("fileID", 0))
            inst = docs.get(int((t.get("m_PrefabInstance") or {}).get("fileID", 0)), (0, {}, False))[1]
            mods = _root_modifications(inst, src)
            if src != ROOT_TRANSFORM and mods is None:
                note = "挂在模型里的别的节点下，按模型根算位置"
            tr = mods   # 嵌套预制体的根：它在本预制体里的位置写在 PrefabInstance 的改动里
            if tr is None:
                break
            continue
        tr = d.get("Transform")
    return pos, rot, scl, note


def _root_modifications(inst: dict, src: int):
    """嵌套预制体实例里改了 src 这个节点的位置、旋转、缩放时（只有实例的根会这样改），按 Transform 的样子返回
    （没改的分量取默认值）；没有这类改动时 None。"""
    mods = ((inst.get("PrefabInstance") or {}).get("m_Modification") or {}).get("m_Modifications") or []
    t = {"m_LocalPosition": {}, "m_LocalRotation": {}, "m_LocalScale": {}}
    hit = False
    for m in mods:
        if int((m.get("target") or {}).get("fileID", 0)) != src:
            continue
        prop = str(m.get("propertyPath", ""))
        key, _, axis = prop.partition(".")
        if key in t and axis in ("x", "y", "z", "w"):
            t[key][axis] = float(m.get("value", 0.0))
            hit = True
    return t if hit else None


def to_godot_basis(rot, scl=(1.0, 1.0, 1.0)) -> list:
    """Unity 旋转 → Godot 基（列向量 x, y, z 依次展开），x 轴取反的镜像换算。"""
    x, y, z, w = rot[0], -rot[1], -rot[2], rot[3]
    cols = []
    for axis in ((1, 0, 0), (0, 1, 0), (0, 0, 1)):
        cols += list(qrot((x, y, z, w), axis))
    return [round(v, 6) for v in cols]


def godot_vec(v) -> list:
    return [round(-v[0], 6), round(v[1], 6), round(v[2], 6)]


# ---- 一个发射器 ----

def emitter_spec(docs: dict, ps: dict, renderer: dict, name: str, mapping: dict, names: dict) -> dict:
    notes = []
    im, em, sh = ps.get("InitialModule", {}), ps.get("EmissionModule", {}), ps.get("ShapeModule", {})
    pos, rot, scl, where = world_transform(docs, ps["m_GameObject"]["fileID"])
    if where:
        notes.append(where)
    mode = int(ps.get("scalingMode", 1))
    if mode == 0:      # 整条层级
        k = sum(abs(s) for s in scl) / 3
    elif mode == 1:    # 只看自己
        own = next((d["Transform"] for _, (c, d, _) in docs.items() if c == 4 and d.get("Transform", {})
                    .get("m_GameObject", {}).get("fileID") == ps["m_GameObject"]["fileID"]), {})
        k = sum(abs(float((own.get("m_LocalScale") or {}).get(a, 1.0))) for a in "xyz") / 3
    else:
        k = 1.0
    shape_k = sum(abs(s) for s in scl) / 3
    life = min_max(im.get("startLifetime"))
    speed = min_max(im.get("startSpeed"))
    size = min_max(im.get("startSize"))
    looping = bool(ps.get("looping", 1))
    rate = min_max(em.get("rateOverTime"))[1] if em.get("enabled", 1) else 0.0
    bursts = [min_max(b.get("countCurve"))[1] for b in em.get("m_Bursts", []) or []] if em.get("enabled", 1) else []
    life_max = max(life[1], 1e-3)
    cap = int(im.get("maxNumParticles", 1000) or 1000)
    amount = max(1, min(cap, int(math.ceil(rate * min(life_max, float(ps.get("lengthInSec", life_max)) if not looping
                                                    else life_max) + sum(bursts)))))
    spec = {
        "name": name,
        "basis": to_godot_basis(rot),
        "origin": godot_vec(pos),
        # simulationSpace 存在 moveWithTransform 里：0 本地（跟着挂件走）、1 世界（留在原地）、2 自定义（按本地）。
        "local_coords": int(ps.get("moveWithTransform", 0)) != 1,
        "amount": amount,
        "lifetime": round(life_max, 4),
        "lifetime_randomness": round(1.0 - life[0] / life_max, 4) if life[0] < life[1] else 0.0,
        "one_shot": not looping,
        "explosiveness": 1.0 if bursts and rate <= 0 else 0.0,
        "preprocess": round(life_max, 4) if ps.get("prewarm") else 0.0,
        "process": {},
        "notes": notes,
    }
    p = spec["process"]
    p["scale"] = [round(size[0] * k, 5), round(size[1] * k, 5)]
    rot0 = min_max(im.get("startRotation"))
    if rot0 != (0.0, 0.0):
        p["angle"] = [round(math.degrees(rot0[0]), 3), round(math.degrees(rot0[1]), 3)]
    p["color_start"] = start_color(im.get("startColor"))
    grav = min_max(im.get("gravityModifier"))[1]
    p["gravity"] = [0.0, round(-9.81 * grav, 4), 0.0]
    _shape(sh, p, speed, k, shape_k, notes)
    for key, (label, fn) in {
        "SizeModule": ("大小随寿命", lambda m: _set(p, "scale_curve", over_life(m.get("curve")))),
        "ColorModule": ("颜色随寿命", lambda m: _set(p, "color_ramp", gradient_points(
            (m.get("gradient") or {}).get("maxGradient")) if int((m.get("gradient") or {}).get("minMaxState", 1)) in (1, 3) else None)),
        "RotationModule": ("旋转", lambda m: _set(p, "angular_velocity", [round(math.degrees(v), 3) for v in min_max(m.get("curve"))])),
        "VelocityModule": ("随寿命速度", lambda m: _velocity(m, p, k, notes)),
        "ForceModule": ("力", lambda m: _force(m, p, k)),
        "ClampVelocityModule": ("限速", lambda m: _clamp(m, p, speed, k, notes)),
        "NoiseModule": ("噪声", lambda m: _set(p, "turbulence", {"strength": round(min_max(m.get("strength"))[1] * k, 4),
                                                              "scale": round(1.0 / max(float(m.get("frequency", 0.5)), 1e-3), 4),
                                                              "speed": round(min_max(m.get("scrollSpeed"))[1], 4)})),
        "UVModule": ("序列帧", lambda m: _uv(m, p, spec)),
        "SubModule": ("子发射器", lambda m: _sub(m, spec, names, notes)),
        "InheritVelocityModule": ("继承速度", lambda m: notes.append("继承发射器速度不做（挂件跟着角色走，影响小）")),
    }.items():
        m = ps.get(key) or {}
        if m.get("enabled"):
            fn(m)
    for key, label in UNSUPPORTED_MODULES.items():
        if (ps.get(key) or {}).get("enabled"):
            notes.append(f"{label}模块不做")
    spec["draw"] = _draw(renderer, mapping, spec, notes)
    return spec


def _set(p, key, value):
    if value is not None:
        p[key] = value


def _shape(sh: dict, p: dict, speed, k: float, shape_k: float, notes: list):
    v = [round(speed[0] * k, 5), round(speed[1] * k, 5)]
    if not sh.get("enabled", 1):
        p.update(emission_shape="point", direction=[0.0, 0.0, 1.0], spread=0.0, initial_velocity=v)
        return
    typ = int(sh.get("type", CONE))
    radius = float((sh.get("radius") or {}).get("value", 1.0)) * shape_k
    thick = float(sh.get("radiusThickness", 1.0))
    sscale = sh.get("m_Scale") or {}
    off = sh.get("m_Position") or {}
    if any(float(off.get(a, 0.0)) for a in "xyz"):
        p["emission_shape_offset"] = godot_vec([float(off.get(a, 0.0)) * shape_k for a in "xyz"])
    srot = sh.get("m_Rotation") or {}
    direction = [0.0, 0.0, 1.0]
    if any(float(srot.get(a, 0.0)) for a in "xyz"):
        q = quat_from_euler_zxy(srot)
        direction = godot_vec(qrot(q, (0.0, 0.0, 1.0)))
    if typ in (SPHERE, HEMISPHERE):
        p.update(emission_shape="sphere" if thick > 0 else "sphere_surface", emission_sphere_radius=round(radius, 5),
                 radial_velocity=v, initial_velocity=[0.0, 0.0], spread=180.0, direction=direction)
        if typ == HEMISPHERE:
            notes.append("半球形发射按整球做")
    elif typ in (CONE, CONE_VOLUME):
        p.update(emission_shape="ring", emission_ring_axis=direction, emission_ring_radius=round(radius, 5),
                 emission_ring_inner_radius=round(radius * (1 - thick), 5), emission_ring_height=0.0,
                 direction=direction, spread=round(float(sh.get("angle", 25.0)), 3), initial_velocity=v)
        if typ == CONE_VOLUME:
            notes.append("锥体内发射按锥底圆面做")
    elif typ == BOX:
        ext = [abs(float(sscale.get(a, 1.0))) * shape_k / 2 for a in "xyz"]
        p.update(emission_shape="box", emission_box_extents=[round(e, 5) for e in ext], direction=direction,
                 spread=0.0, initial_velocity=v)
    elif typ == CIRCLE:
        p.update(emission_shape="ring", emission_ring_axis=direction, emission_ring_radius=round(radius, 5),
                 emission_ring_inner_radius=round(radius * (1 - thick), 5), emission_ring_height=0.0,
                 radial_velocity=v, initial_velocity=[0.0, 0.0], direction=direction, spread=180.0, flatness=1.0)
    else:
        p.update(emission_shape="point", direction=direction, spread=180.0, initial_velocity=v)
        notes.append(f"发射形状 {typ} 不认识，按点发射、四面八方")
    if typ != BOX and any(abs(float(sscale.get(a, 1.0)) - 1.0) > 1e-3 for a in "xyz"):
        notes.append("形状的非等比缩放不做")


def _velocity(m: dict, p: dict, k: float, notes: list):
    """随寿命的速度（Unity 每帧加上的一个速度）→ 按平均值并进初速度：方向改成 方向 × 平均初速 + 它，大小跟着变。"""
    v = godot_vec([sum(min_max(m.get(a))) / 2 * k for a in "xyz"])
    if any(v):
        d = p.get("direction", [0.0, 0.0, 1.0])
        lo, hi = p.get("initial_velocity", [0.0, 0.0])
        avg = (lo + hi) / 2
        total = [d[i] * avg + v[i] for i in range(3)]
        speed = math.sqrt(sum(x * x for x in total))
        if speed > 1e-6:
            p["direction"] = [round(x / speed, 5) for x in total]
            p["initial_velocity"] = [round(max(0.0, lo - avg + speed), 5), round(hi - avg + speed, 5)]
        notes.append("随寿命的速度按平均速度加进初速度方向")
    if any(min_max(m.get(a))[1] for a in ("orbitalX", "orbitalY", "orbitalZ", "radial")):
        notes.append("绕转、径向速度不做")


def _clamp(m: dict, p: dict, speed, k: float, notes: list):
    """限速：超过上限的速度每帧按 dampen 收回去。Godot 没有限速，按减速度近似：初速超出上限的部分半秒内减掉。"""
    limit = min_max(m.get("magnitude"))[1] * k
    over = speed[1] * k - limit
    if over > 0 and float(m.get("dampen", 0.0)) > 0:
        p["damping"] = [round(over * 2, 4), round(over * 2, 4)]
    notes.append("限速按阻尼近似")


def _force(m: dict, p: dict, k: float):
    f = [sum(min_max(m.get(a))) / 2 * k for a in "xyz"]
    g = godot_vec(f)
    p["gravity"] = [round(a + b, 4) for a, b in zip(p.get("gravity", [0.0, 0.0, 0.0]), g)]


def _uv(m: dict, p: dict, spec: dict):
    h, v = int(m.get("tilesX", 1) or 1), int(m.get("tilesY", 1) or 1)
    spec["anim"] = [h, v]
    cycles = float(m.get("cycles", 1.0) or 1.0)
    p["anim_speed"] = [cycles, cycles]
    start = min_max(m.get("startFrame"))
    if start[1] > 0:
        p["anim_offset"] = [round(start[0], 4), round(start[1], 4)]


def _sub(m: dict, spec: dict, names: dict, notes: list):
    subs = m.get("subEmitters") or []
    for s in subs:
        fid = int((s.get("emitter") or {}).get("fileID", 0))
        if fid in names and int(s.get("type", 0)) == 2:   # 2 = 死亡时
            spec["sub_emitter"] = names[fid]
            return
    notes.append("子发射器只做“粒子消失时”那种")


def _draw(renderer: dict, mapping: dict, spec: dict, notes: list) -> dict:
    mode = int(renderer.get("m_RenderMode", 0))
    d = {"facing": "mesh" if mode == 4 else "billboard"}
    if mode == 1:
        notes.append("拉伸朝向（Stretched Billboard）按普通朝向相机做")
    elif mode in (2, 3):
        notes.append("水平/竖直朝向按普通朝向相机做")
    d.update({k: v for k, v in mapping.items() if k in ("texture", "blend", "color", "intensity", "alpha_from_red", "mesh",
                                                        "color_from_texture", "vertex_color_power", "shader")})
    if "texture" not in d:
        d["texture"] = FX_DOT
        notes.append("材质贴图认不出，用自制的柔光点")
    if mode == 4 and not d.get("mesh"):
        d["facing"] = "billboard"
        notes.append("网格粒子认不出网格，按朝向相机的面片做")
    if spec.get("anim"):
        d["anim"] = spec.pop("anim")
    return d


# ---- 整个预制体 ----

def convert(prefab: Path, mapping: dict = None) -> dict:
    """预制体上全部发射器：{"emitters": [描述…]}。mapping：发射器名（去掉 “ (n)”）或 "guid:<粒子材质编号>" → 材质设置
    （texture、blend、color、intensity、alpha_from_red、mesh，路径是快照里的源文件），编号优先。"""
    docs = prefab_documents(prefab)
    systems = sorted(((fid, d["ParticleSystem"]) for fid, (cls, d, _) in docs.items() if cls == 198 and d),
                     key=lambda x: (_go_name(docs, x[1]["m_GameObject"]["fileID"]), x[0]))
    # 同名的发射器（Unity 里常见“PS_shizi (1)”这种，也有完全同名的）在 Godot 里要不同的节点名：重名的加 “~n”。
    names, used = {}, {}
    for fid, ps in systems:
        name = _go_name(docs, ps["m_GameObject"]["fileID"])
        n = used.get(name, 0)
        used[name] = n + 1
        names[fid] = name if n == 0 else f"{name}~{n}"
    renderers = {d["ParticleSystemRenderer"]["m_GameObject"]["fileID"]: d["ParticleSystemRenderer"]
                 for _, (cls, d, _) in docs.items() if cls == 199 and d}
    emitters = []
    for fid, ps in systems:
        base = re.sub(r" \(\d+\)$", "", _go_name(docs, ps["m_GameObject"]["fileID"]))
        r = renderers.get(ps["m_GameObject"]["fileID"], {})
        mat = next((str(m.get("guid")) for m in r.get("m_Materials") or [] if isinstance(m, dict) and m.get("guid")), "")
        m = (mapping or {}).get("guid:" + mat) or (mapping or {}).get(base, {})
        emitters.append(emitter_spec(docs, ps, r, names[fid], m, names))
    return {"emitters": emitters}


def _go_name(docs: dict, go: int) -> str:
    cls, d, _ = docs.get(go, (0, {}, False))
    return str((d.get("GameObject") or {}).get("m_Name") or f"PS{go}")
