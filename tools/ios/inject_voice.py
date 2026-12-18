#!/usr/bin/env python3
"""Build party voice into a Godot-exported Xcode project (SEN-C-886; idempotent).

Copies the LiveKit bridge package (native/voice/apple, LiveKit Swift 2.17.0) beside the project as SensenVoiceApple and
links its library into the app as a local Swift package; copies GodotVoiceIOS.swift (the loopback UDP side of
modules/net/voice_backend_ios.gd), its bootstrap GodotVoiceBoot.m and NativeBridgeKey.swift (the bridges' key) next to
the app sources and registers them. The microphone's purpose strings come with inject_store_config.py. Xcode resolves
LiveKit and its two binary frameworks (WebRTC, uniffi) from GitHub at the first build, pinned by Package.resolved.
"""
import argparse
from pathlib import Path
import re
import shutil

HERE = Path(__file__).resolve().parent
PACKAGE = HERE.parent.parent / "native" / "voice" / "apple"
PACKAGE_DIR = "SensenVoiceApple"
PRODUCT = "SensenVoiceApple"
# Ids of our own (AA…D*): the other injectors use AA…B* and AA…C*.
KEY_REF, KEY_BUILD = "AA00000000000000000000D1", "AA00000000000000000000D2"
VOICE_REF, VOICE_BUILD = "AA00000000000000000000D3", "AA00000000000000000000D4"
BOOT_REF, BOOT_BUILD = "AA00000000000000000000D5", "AA00000000000000000000D6"
PACKAGE_REF, PRODUCT_DEP, PRODUCT_BUILD = "AA00000000000000000000D7", "AA00000000000000000000D8", "AA00000000000000000000D9"
PRODUCT_EMBED = "AA00000000000000000000DA"
TARGET = "D0BCFE3318AEBDA2004A7AAE"      # the app target, as Godot's template names it
FRAMEWORKS = "D0BCFE3118AEBDA2004A7AAE"  # its Frameworks phase
SOURCES = "D0BCFE3018AEBDA2004A7AAE"     # its Sources phase
EMBED = "90A13CD024AA68E500E8464F"       # its Embed Frameworks phase
APP_GROUP = "D0BCFE4118AEBDA2004A7AAE"   # the sensen group
PROJECT = "D0BCFE2C18AEBDA2004A7AAE"
# Local Swift packages need Xcode 15's project format.
OBJECT_VERSION = 60


def sources(name: str, ref: str, build: str, kind: str):
    return (f"\t\t{build} /* {name} in Sources */ = {{isa = PBXBuildFile; fileRef = {ref} /* {name} */; }};",
            f"\t\t{ref} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = {kind}; path = {name}; "
            f"sourceTree = \"<group>\"; }};",
            f"\t\t\t\t{ref} /* {name} */,", f"\t\t\t\t{build} /* {name} in Sources */,")


def block(t: str, object_id: str) -> tuple:
    """The span of one object's `{ … };` in the pbxproj (its first definition)."""
    m = re.search(re.escape(object_id) + r"(?: /\*[^*]*\*/)? = \{", t)
    if not m:
        raise SystemExit(f"project.pbxproj: object {object_id} not found")
    depth, i = 0, m.end() - 1
    while True:
        depth += {"{": 1, "}": -1}.get(t[i], 0)
        i += 1
        if depth == 0:
            return m.start(), i


def into_list(t: str, object_id: str, key: str, item: str, before: str) -> str:
    """`item` into the object's list `key` (made, before the line starting `before`, when it has none)."""
    start, end = block(t, object_id)
    body = t[start:end]
    m = re.search(r"\n(\t+)" + key + r" = \(\n", body)
    if m:
        at = m.end()
        body = body[:at] + item + "\n" + body[at:]
    else:
        line = re.search(r"\n(\t+)" + before, body)
        if not line:
            raise SystemExit(f"project.pbxproj: {before} not found in {object_id}")
        tabs = line.group(1)
        body = body[:line.start()] + f"\n{tabs}{key} = (\n{item}\n{tabs});" + body[line.start():]
    return t[:start] + body + t[end:]


def section(t: str, name: str, entry: str) -> str:
    end = f"/* End {name} section */"
    if end in t:
        return t.replace(end, entry + "\n" + end, 1)
    if "\t};\n\trootObject" not in t:
        raise SystemExit("project.pbxproj: end of objects not found")
    return t.replace("\t};\n\trootObject", f"/* Begin {name} section */\n{entry}\n{end}\n\t}};\n\trootObject", 1)


def pbxproj(t: str) -> str:
    if f"{VOICE_REF} /* GodotVoiceIOS.swift */" in t:
        return t
    files = [("GodotVoiceIOS.swift", VOICE_REF, VOICE_BUILD, "sourcecode.swift"),
             ("GodotVoiceBoot.m", BOOT_REF, BOOT_BUILD, "sourcecode.c.objc")]
    if "path = NativeBridgeKey.swift;" not in t:   # inject_local_notify.py adds it to the G3 project with the same ids
        files.insert(0, ("NativeBridgeKey.swift", KEY_REF, KEY_BUILD, "sourcecode.swift"))
    for name, ref, build, kind in files:
        build_line, ref_line, child, phase = sources(name, ref, build, kind)
        t = section(t, "PBXBuildFile", build_line)
        t = section(t, "PBXFileReference", ref_line)
        t = into_list(t, APP_GROUP, "children", child, "path = ")
        t = into_list(t, SOURCES, "files", phase, "runOnlyForDeploymentPostprocessing")
    t = section(t, "PBXBuildFile", f"\t\t{PRODUCT_BUILD} /* {PRODUCT} in Frameworks */ = {{isa = PBXBuildFile; "
                f"productRef = {PRODUCT_DEP} /* {PRODUCT} */; }};")
    t = into_list(t, FRAMEWORKS, "files", f"\t\t\t\t{PRODUCT_BUILD} /* {PRODUCT} in Frameworks */,",
                  "runOnlyForDeploymentPostprocessing")
    # the library is a dynamic framework (Package.swift): Xcode links it, but only copies it into the app from here
    t = section(t, "PBXBuildFile", f"\t\t{PRODUCT_EMBED} /* {PRODUCT} in Embed Frameworks */ = {{isa = PBXBuildFile; "
                f"productRef = {PRODUCT_DEP} /* {PRODUCT} */; settings = {{ATTRIBUTES = (CodeSignOnCopy, ); }}; }};")
    t = into_list(t, EMBED, "files", f"\t\t\t\t{PRODUCT_EMBED} /* {PRODUCT} in Embed Frameworks */,",
                  "runOnlyForDeploymentPostprocessing")
    t = into_list(t, TARGET, "packageProductDependencies", f"\t\t\t\t{PRODUCT_DEP} /* {PRODUCT} */,", "productReference")
    t = into_list(t, PROJECT, "packageReferences",
                  f"\t\t\t\t{PACKAGE_REF} /* XCLocalSwiftPackageReference \"{PACKAGE_DIR}\" */,", "projectDirPath")
    t = section(t, "XCLocalSwiftPackageReference",
                f"\t\t{PACKAGE_REF} /* XCLocalSwiftPackageReference \"{PACKAGE_DIR}\" */ = {{\n"
                f"\t\t\tisa = XCLocalSwiftPackageReference;\n\t\t\trelativePath = {PACKAGE_DIR};\n\t\t}};")
    t = section(t, "XCSwiftPackageProductDependency",
                f"\t\t{PRODUCT_DEP} /* {PRODUCT} */ = {{\n\t\t\tisa = XCSwiftPackageProductDependency;\n"
                f"\t\t\tpackage = {PACKAGE_REF} /* XCLocalSwiftPackageReference \"{PACKAGE_DIR}\" */;\n"
                f"\t\t\tproductName = {PRODUCT};\n\t\t}};")
    version = re.search(r"objectVersion = (\d+);", t)
    if not version:
        raise SystemExit("project.pbxproj: no objectVersion")
    if int(version.group(1)) < OBJECT_VERSION:
        t = t.replace(version.group(0), f"objectVersion = {OBJECT_VERSION};", 1)
        t = re.sub(r'compatibilityVersion = "[^"]*";', 'compatibilityVersion = "Xcode 15.0";', t, count=1)
    return t


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, required=True, help="path to sensen.xcodeproj")
    args = parser.parse_args()
    project = args.project.resolve()
    root, app_dir = project.parent, project.parent / "sensen"

    package = root / PACKAGE_DIR
    if package.exists():
        shutil.rmtree(package)
    package.mkdir()
    for name in ("Package.swift", "Package.resolved"):
        shutil.copyfile(PACKAGE / name, package / name)
    shutil.copytree(PACKAGE / "Sources", package / "Sources")
    for name in ("NativeBridgeKey.swift", "GodotVoiceIOS.swift", "GodotVoiceBoot.m"):
        shutil.copyfile(HERE / name, app_dir / name)

    path = project / "project.pbxproj"
    before = path.read_text()
    after = pbxproj(before)
    if after != before:
        path.write_text(after)
    print(f"party voice injected into {project}" if after != before else f"party voice: {project} up to date")


if __name__ == "__main__":
    main()
