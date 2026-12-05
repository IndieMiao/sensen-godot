import argparse, csv, json, os, shutil, stat, sys
from pathlib import Path
import addressables, batch as batch_mod, naming, parts as parts_mod

# 移动端贴图导入预设（spec §4.6 步骤2）：新 png 首次落地时若旁边还没有 .import，
# 写入这份最小模板——importer/type 之外只带 [params]，缺失的 uid/path/[deps] 由 Godot
# 在实际导入时补全。已存在 .import 的文件不会被这里覆盖（幂等：不破坏已导入产物或
# 后续在编辑器里手工调整过的设置）。
_PNG_IMPORT_PRESET = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=false
mipmaps/generate=true
process/size_limit=512
detect_3d/compress_to=0
"""

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--unity-root", required=True)
    ap.add_argument("--godot-root", required=True)
    ap.add_argument("--samples", default="samples.json")
    ap.add_argument("--overrides", default="overrides.json")
    ap.add_argument("--out", default="out")
    ap.add_argument("--batch", help="按 Unity 目录整批转换（批次清单，如 batch1.json），产物进 assets/avatar/packs/")
    ap.add_argument("--addressables", help="Addressables 组目录（AssetGroups），用来把材质的着色器编号对到文件；"
                                           "缺省用快照旁边的 <快照>-addressables/AddressableAssetsData/AssetGroups（SEN-C-428）")
    args = ap.parse_args()

    unity_root = Path(args.unity_root).resolve()
    godot_root = Path(args.godot_root).resolve()
    out_dir = Path(args.out); out_dir.mkdir(parents=True, exist_ok=True)
    if args.batch:
        overrides = json.loads(Path(args.overrides).read_text(encoding="utf-8"))
        groups = Path(args.addressables) if args.addressables else \
            Path(str(unity_root) + "-addressables") / "AddressableAssetsData/AssetGroups"
        if not groups.is_dir():
            print(f"WARN: 没有 Addressables 组目录 {groups}，材质的着色器只能按参数名比对")
        sys.exit(_convert_batch(unity_root, godot_root, batch_mod.load_batch(args.batch), overrides, out_dir,
                                [groups] if groups.is_dir() else []))
    samples = json.loads(Path(args.samples).read_text(encoding="utf-8"))
    overrides = json.loads(Path(args.overrides).read_text(encoding="utf-8")) if Path(args.overrides).is_file() else {}

    report = parts_mod.Report()
    registry = naming.SlugRegistry()
    _ = addressables.load_guid_table(unity_root)  # 一期保留备用（overrides/约定已覆盖样例）；全量迁移时启用
    recipes, guid_rows = [], []

    base_dir = unity_root / "Assets/_Gensen/Characters/BaseCharacter"
    base_fbx = base_dir / "Models/SK_DtBase.fbx"
    base = {"fbx": _stage(base_fbx, godot_root, "base", report),
            "anim_fbx": {k: _stage(base_dir / f"Animations/{v}", godot_root, "base", report)
                         for k, v in {"idle": "dt@idle02.fbx", "walk": "dt@walk01.fbx", "run": "dt@run01.fbx"}.items()}}

    # 基础部件的 FBX/贴图不在部件目录约定内（Models/ 与 Texture/）：用 build_recipe 的 forced
    # 参数强制注入（不依赖 overrides 字典的 key——base_parts 的文件名 slug 与资产内 partName
    # 解析出的 part_id 并不总是一致，例如 ap_cloth00.asset 的 partName 其实是 "cloth0"）。
    base_forced = {"fbx": str(base_fbx), "folder": str(base_dir / "Texture"),
                   "mat_folder": str(base_dir / "Material")}
    for name in samples.get("base_parts", []):
        r = parts_mod.build_recipe(unity_root, name, 0, overrides, registry, report, forced=base_forced)
        if r:
            recipes.append(r)
    for item in samples.get("parts", []):
        if "tier" not in item:
            report.warn(f"{item['asset']}: tier 未声明，默认 0")
        r = parts_mod.build_recipe(unity_root, item["asset"], int(item.get("tier", 0)), overrides, registry, report,
                                   part_id=item.get("id"))
        if r:
            recipes.append(r)

    for r in recipes:
        sid = r["id"]
        # albedo_as：贴图落进 source/<id>/ 时用的文件名（如去掉 Unity 重名后缀里的空格 "…_D 2.png"）。
        albedo_as = (overrides.get(sid) or {}).get("albedo_as")
        r["fbx"] = _stage(Path(r["fbx"]), godot_root, sid, report)
        for m in r["materials"]:
            # res:// 直通值（overrides 指向仓库内资产）不拷贝、原样进 recipe
            m["albedo"] = m["albedo"] if str(m["albedo"]).startswith("res://") \
                else (_stage(m["albedo"], godot_root, sid, report, albedo_as) if m["albedo"] else None)
            m["ao"] = m["ao"] if str(m["ao"]).startswith("res://") \
                else (_stage(m["ao"], godot_root, sid, report) if m["ao"] else None)
        # 样例里写了 "id" 的 NPC 变体和原件共用同一个 unity_guid：以后按 guid 反查部件时要排除 npc_only 的 id。
        guid_rows.append((r["unity_guid"], sid))

    (out_dir / "recipes.json").write_text(
        json.dumps({"version": 1, "base": base, "parts": recipes}, indent=2, default=str), encoding="utf-8")
    with (out_dir / "guid_map.csv").open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f); w.writerow(["unity_guid", "part_id"]); w.writerows(guid_rows)
    rpt = ["ERROR: " + e for e in report.errors] + ["WARN: " + w for w in report.warnings]
    (out_dir / "report.txt").write_text("\n".join(rpt) or "clean", encoding="utf-8")
    print("\n".join(rpt) or "clean")
    if report.errors:
        sys.exit(1)

def _convert_batch(unity_root: Path, godot_root: Path, spec: dict, overrides: dict, out_dir: Path,
                   groups_dirs=()) -> int:
    """整批转换（batch.py）：每个目录一个包，源文件按快照里相对 Characters 的路径落到
    assets/avatar/packs/<包>/source/，同一模型、贴图在包里只放一份。已在内置清单里的部件
    （按部件编号，NPC 改色件除外）不重复转换，id 也不重复占用。"""
    manifest = json.loads((godot_root / "assets/avatar/parts_manifest.json").read_text(encoding="utf-8"))
    npc = set(json.loads((godot_root / "assets/avatar/npc_only.json").read_text(encoding="utf-8"))["npc_only"])
    registry = naming.SlugRegistry()
    ids = {registry.claim(p["id"]) for p in manifest["parts"]}
    builtin = {p["unity_guid"]: p["id"] for p in manifest["parts"]
               if p["id"] not in npc and p.get("unity_guid") not in ("", "None", None)}
    # 内置清单里 cloth11 的编号还是旧代码写的 "None"（SEN-C-428 第 1 节），按 overrides 补的编号认。
    for asset, entry in overrides.items():
        pid = naming.slug(asset[3:]) if asset.startswith("ap_") else None
        if pid in ids and pid not in npc and entry.get("unity_guid"):
            builtin.setdefault(entry["unity_guid"], pid)
    report = parts_mod.Report()
    b = batch_mod.Batch(unity_root, overrides, groups_dirs)
    recipes, rows = b.recipes(spec["dirs"], registry, report, builtin)
    char = unity_root / batch_mod.CHAR
    for r in recipes:
        dst = lambda src: _stage_at(Path(src), godot_root,
                                    Path(batch_mod.PACKS_DIR) / r["pack"] / "source" / pack_source_rel(Path(src).relative_to(char)),
                                    report)
        r["fbx"] = dst(r["fbx"])
        if r.get("anim_fbx"):
            r["anim_fbx"] = dst(r["anim_fbx"])
        for m in r["materials"]:
            for k in ("albedo", "ao"):
                if m[k] and not str(m[k]).startswith("res://"):
                    m[k] = dst(m[k])
    (out_dir / "recipes.json").write_text(
        json.dumps({"version": 1, "batch": spec.get("name", ""), "parts": recipes}, indent=2, default=str), encoding="utf-8")
    (out_dir / "batch_rows.json").write_text(json.dumps(rows, indent=1, ensure_ascii=False, default=str), encoding="utf-8")
    with (out_dir / "guid_map.csv").open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f); w.writerow(["unity_guid", "part_id"]); w.writerows((r["unity_guid"], r["id"]) for r in recipes)
    write_material_report(rows, out_dir / "materials.csv")
    write_rig_report(rows, out_dir / "rigs.csv")
    rpt = ["ERROR: " + e for e in report.errors] + ["WARN: " + w for w in report.warnings]
    (out_dir / "report.txt").write_text("\n".join(rpt) or "clean", encoding="utf-8")
    print("\n".join(rpt) or "clean")
    print(f"{len(recipes)} 件配方，{len(rows)} 个部件定义")
    return 1 if report.errors else 0

MATERIAL_STATUS = {"ok": "能转", "approx": "近似", "unsupported": "转不了", "no_material": "没找到材质"}

def write_material_report(rows: list, path: Path) -> None:
    """每件部件的材质转换结果（SEN-C-454）：用的哪个材质、对到哪个着色器、能不能转和原因。"""
    with path.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["unity_dir", "part_id", "material", "shader", "result", "notes"])
        for r in rows:
            if r.get("status") != "ok":
                continue
            w.writerow([r["pak"], r["id"], r.get("material") or "", r.get("shader") or "",
                        MATERIAL_STATUS.get(r.get("material_status"), r.get("material_status") or ""),
                        "；".join(r.get("material_notes") or [])])

RIG_RESULT = {"animated": "带骨架和待机动画", "static": "按静态挂件转"}

def write_rig_report(rows: list, path: Path) -> None:
    """自带骨骼和待机动画的挂件（SEN-C-456）：用的模型、待机动画和结果。"""
    with path.open("w", newline="", encoding="utf-8") as f:
        w = csv.writer(f)
        w.writerow(["unity_dir", "part_id", "model", "anim", "result", "notes"])
        for r in rows:
            if r.get("status") == "ok" and r.get("rig"):
                w.writerow([r["pak"], r["id"], r["fbx"], r.get("anim") or "", RIG_RESULT.get(r["rig"], r["rig"]),
                            "；".join(r.get("rig_notes") or [])])

def pack_source_rel(rel: Path) -> Path:
    """包内源文件的相对路径：名为 Textures（任意大小写）的目录一律写成小写 textures。
    Godot 的 FBX 导入在 FBX 里记的贴图路径找不到时，按小写 <模型目录>/textures/<文件名>
    去找；macOS 不分大小写能找到 Textures/，导入场景就记下小写路径，到区分大小写的
    Android 上找不到贴图（SEN-C-443）。"""
    return Path(*("textures" if part.lower() == "textures" else part for part in rel.parts))

def _stage(src, godot_root: Path, part_id: str, report, name: str = None) -> str:
    """拷贝到 assets/avatar/source/<part_id>/，返回 res:// 路径。同名文件真正幂等覆盖：用
    copyfile（不像 copy2 那样拷贝源文件的元数据/系统标志——Unity 源文件本身可能带只读/
    uchg 等不可变标志，copy2 会把它们连带复制到目标文件上，导致下一次运行覆盖同名文件时
    PermissionError）。覆盖前若目标已存在且不可写，先清掉不可变标志/加上写权限。"""
    src = Path(src)
    if not src.is_file():
        report.error(f"{part_id}: 源文件缺失 {src}")
        return ""
    return _stage_at(src, godot_root, Path("assets/avatar/source") / part_id / (name or src.name), report)

def _stage_at(src: Path, godot_root: Path, rel_dst: Path, report) -> str:
    """把 src 拷到仓库里的 rel_dst，返回 res:// 路径；新 png 旁边补移动端导入预设。"""
    if not src.is_file():
        report.error(f"源文件缺失 {src}")
        return ""
    dst = godot_root / rel_dst
    dst.parent.mkdir(parents=True, exist_ok=True)
    if dst.exists():
        try:
            os.chflags(dst, 0)  # 清 uchg 等标志（macOS；非 macOS 平台没有 chflags）
        except (AttributeError, OSError):
            pass
        try:
            dst.chmod(dst.stat().st_mode | stat.S_IWUSR)
        except OSError:
            pass
    shutil.copyfile(src, dst)
    if dst.suffix.lower() == ".png":
        import_path = dst.parent / (dst.name + ".import")
        if not import_path.exists():
            import_path.write_text(_PNG_IMPORT_PRESET, encoding="utf-8")
    return "res://" + dst.relative_to(godot_root).as_posix()

if __name__ == "__main__":
    main()
