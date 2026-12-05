"""overrides.json 自身的格式约束（不需要 Unity 工程）。按 ap 资产名的条目只修部件身份，
按部件 id 的条目只放路径，路径一律相对 Unity 工程根目录或 res://。"""
import json, re
from pathlib import Path
import naming

OVERRIDES = json.loads((Path(__file__).resolve().parent.parent / "overrides.json").read_text(encoding="utf-8"))
PATH_KEYS = {"fbx", "folder", "albedo", "ao", "mat_folder", "material", "anim"}

def test_asset_entries_only_fix_identity():
    for key, entry in OVERRIDES.items():
        if not key.startswith("ap_"):
            continue
        assert set(entry) <= {"part_name", "unity_guid"}, key
        if "part_name" in entry:
            naming.slug(entry["part_name"])
        if "unity_guid" in entry:
            assert re.fullmatch(r"[0-9a-f]{32}", entry["unity_guid"]), key

def test_renamed_parts_get_distinct_ids():
    ids = [naming.slug(e["part_name"]) for k, e in OVERRIDES.items() if k.startswith("ap_") and "part_name" in e]
    assert len(ids) == len(set(ids))

def test_part_entries_use_portable_paths():
    for key, entry in OVERRIDES.items():
        if key.startswith(("ap_", "_")):
            continue
        assert naming.slug(key) == key, key
        for k, v in entry.items():
            if k in PATH_KEYS:
                assert v.startswith(("Assets/", "res://")), f"{key}.{k}={v}"

def test_pending_lists_unity_paths_with_reasons():
    pending = OVERRIDES["_pending"]
    assert pending
    for path, reason in pending.items():
        assert path.startswith("Assets/") and path.endswith(".asset") and reason
