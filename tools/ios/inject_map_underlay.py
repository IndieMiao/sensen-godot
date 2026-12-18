#!/usr/bin/env python3
"""Add the native map (MapUnderlay.swift, its G3Spike.mm bootstrap and Mapbox's SwiftPM package) to a Godot-exported
Xcode project (idempotent).

SEN-C-884: MapUnderlay is the iOS twin of Android's GodotMap plugin (Mapbox under the transparent Godot view, driven over
loopback UDP 46464 by MapBridgeIOS). Copies both files next to the app sources, registers them in the Sources phase and
links MapboxMaps (mapbox-maps-ios 11.x, resolved by xcodebuild). The IDs are setup_ios_g3.sh's, which
inject_apple_sign_in.py and inject_local_notify.py anchor on. Every change is checked afterwards: a template whose anchors
moved stops the build instead of shipping without a map.
SEN-C-885: also the parcel layers (ParcelMapController.swift, ParcelPayload.swift) and the C-313 miniature parts as app
resources gensen_mini_<name>.glb (Android packages the same files as assets, setup_android_build.sh).
"""
import argparse
from pathlib import Path
import re
import shutil

HERE = Path(__file__).resolve().parent
FILES = ["G3Spike.mm", "MapUnderlay.swift", "ParcelMapController.swift", "ParcelPayload.swift"]
MINIATURES = HERE.parent.parent / "assets" / "dynamic_farm" / "map_miniatures"
MODELS = ["base_1", "base_2", "base_3", "cottage", "coop", "barn", "sheep_pen"]
# (file reference, build file) ids per model: AA…E0/E1 onwards.
MODEL_IDS = [(f"AA00000000000000000000E{2 * i:X}", f"AA00000000000000000000E{2 * i + 1:X}") for i in range(len(MODELS))]
MAPBOX_MINIMUM = "11.28.0"

BUILD_FILES = (
    "\t\tAA00000000000000000000B2 /* G3Spike.mm in Sources */ = {isa = PBXBuildFile; fileRef = AA00000000000000000000B1 /* G3Spike.mm */; };\n"
    "\t\tAA00000000000000000000B4 /* MapUnderlay.swift in Sources */ = {isa = PBXBuildFile; fileRef = AA00000000000000000000B3 /* MapUnderlay.swift */; };\n"
    "\t\tAA00000000000000000000C3 /* MapboxMaps in Frameworks */ = {isa = PBXBuildFile; productRef = AA00000000000000000000C2 /* MapboxMaps */; };\n"
    "\t\tAA00000000000000000000C5 /* ParcelMapController.swift in Sources */ = {isa = PBXBuildFile; fileRef = AA00000000000000000000C4 /* ParcelMapController.swift */; };\n"
    "\t\tAA00000000000000000000C7 /* ParcelPayload.swift in Sources */ = {isa = PBXBuildFile; fileRef = AA00000000000000000000C6 /* ParcelPayload.swift */; };\n"
    + "".join(f"\t\t{build} /* gensen_mini_{name}.glb in Resources */ = {{isa = PBXBuildFile; fileRef = {ref} /* gensen_mini_{name}.glb */; }};\n"
              for name, (ref, build) in zip(MODELS, MODEL_IDS)))
FILE_REFS = (
    "\t\tAA00000000000000000000B1 /* G3Spike.mm */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.cpp.objcpp; path = G3Spike.mm; sourceTree = \"<group>\"; };\n"
    "\t\tAA00000000000000000000B3 /* MapUnderlay.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = MapUnderlay.swift; sourceTree = \"<group>\"; };\n"
    "\t\tAA00000000000000000000C4 /* ParcelMapController.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = ParcelMapController.swift; sourceTree = \"<group>\"; };\n"
    "\t\tAA00000000000000000000C6 /* ParcelPayload.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = ParcelPayload.swift; sourceTree = \"<group>\"; };\n"
    + "".join(f"\t\t{ref} /* gensen_mini_{name}.glb */ = {{isa = PBXFileReference; lastKnownFileType = file; path = gensen_mini_{name}.glb; sourceTree = \"<group>\"; }};\n"
              for name, (ref, _) in zip(MODELS, MODEL_IDS)))
GROUP = ("\t\t\t\tAA00000000000000000000B1 /* G3Spike.mm */,\n\t\t\t\tAA00000000000000000000B3 /* MapUnderlay.swift */,\n"
         "\t\t\t\tAA00000000000000000000C4 /* ParcelMapController.swift */,\n\t\t\t\tAA00000000000000000000C6 /* ParcelPayload.swift */,\n"
         + "".join(f"\t\t\t\t{ref} /* gensen_mini_{name}.glb */,\n" for name, (ref, _) in zip(MODELS, MODEL_IDS)))
SOURCES = ("\t\t\t\tAA00000000000000000000B2 /* G3Spike.mm in Sources */,\n"
           "\t\t\t\tAA00000000000000000000B4 /* MapUnderlay.swift in Sources */,\n"
           "\t\t\t\tAA00000000000000000000C5 /* ParcelMapController.swift in Sources */,\n"
           "\t\t\t\tAA00000000000000000000C7 /* ParcelPayload.swift in Sources */,\n")
RESOURCES = "".join(f"\t\t\t\t{build} /* gensen_mini_{name}.glb in Resources */,\n" for name, (_, build) in zip(MODELS, MODEL_IDS))
SECTIONS = f'''/* Begin XCRemoteSwiftPackageReference section */
\t\tAA00000000000000000000C1 /* XCRemoteSwiftPackageReference "mapbox-maps-ios" */ = {{
\t\t\tisa = XCRemoteSwiftPackageReference;
\t\t\trepositoryURL = "https://github.com/mapbox/mapbox-maps-ios.git";
\t\t\trequirement = {{
\t\t\t\tkind = upToNextMajorVersion;
\t\t\t\tminimumVersion = {MAPBOX_MINIMUM};
\t\t\t}};
\t\t}};
/* End XCRemoteSwiftPackageReference section */

/* Begin XCSwiftPackageProductDependency section */
\t\tAA00000000000000000000C2 /* MapboxMaps */ = {{
\t\t\tisa = XCSwiftPackageProductDependency;
\t\t\tpackage = AA00000000000000000000C1 /* XCRemoteSwiftPackageReference "mapbox-maps-ios" */;
\t\t\tproductName = MapboxMaps;
\t\t}};
/* End XCSwiftPackageProductDependency section */
'''


def insert(text, pattern, addition, what):
    """Insert `addition` right after the first match of `pattern` (a regex ending where the addition goes)."""
    match = re.search(pattern, text, re.S)
    if match is None:
        raise SystemExit(f"inject_map_underlay: no {what} in the exported project")
    return text[:match.end()] + addition + text[match.end():]


def inject(text):
    text = insert(text, r"/\* Begin PBXBuildFile section \*/\n", BUILD_FILES, "PBXBuildFile section")
    text = insert(text, r"/\* Begin PBXFileReference section \*/\n", FILE_REFS, "PBXFileReference section")
    # The app's own group: the one holding dummy.cpp.
    text = insert(text, r"\n[ \t]*1FF8DBB01FBA9DE1009DE660 /\* dummy\.cpp \*/,\n", GROUP, "app source group")
    text = insert(text, r"isa = PBXSourcesBuildPhase;.*?files = \(\n", SOURCES, "Sources phase")
    text = insert(text, r"isa = PBXResourcesBuildPhase;.*?files = \(\n", RESOURCES, "Resources phase")
    text = insert(text, r"isa = PBXFrameworksBuildPhase;.*?files = \(\n",
                  "\t\t\t\tAA00000000000000000000C3 /* MapboxMaps in Frameworks */,\n", "Frameworks phase")
    # The app target's package products (Godot writes no packageProductDependencies of its own).
    text = insert(text, r"isa = PBXNativeTarget;.*?\n(?=[ \t]*name = )",
                  "\t\t\tpackageProductDependencies = (\n\t\t\t\tAA00000000000000000000C2 /* MapboxMaps */,\n\t\t\t);\n",
                  "app target")
    text = insert(text, r"isa = PBXProject;.*?hasScannedForEncodings = 0;\n",
                  "\t\t\tpackageReferences = (\n"
                  "\t\t\t\tAA00000000000000000000C1 /* XCRemoteSwiftPackageReference \"mapbox-maps-ios\" */,\n\t\t\t);\n",
                  "project object")
    return insert(text, r"\n(?=\t\};\n\trootObject = )", SECTIONS, "end of the objects")


def check(text):
    for needle, count in [("/* G3Spike.mm in Sources */", 2), ("/* MapUnderlay.swift in Sources */", 2),
                          ("/* MapboxMaps in Frameworks */", 2), ("/* MapboxMaps */,", 1),
                          ("/* ParcelMapController.swift in Sources */", 2), ("/* ParcelPayload.swift in Sources */", 2),
                          *((f"/* gensen_mini_{name}.glb in Resources */", 2) for name in MODELS),
                          ("XCRemoteSwiftPackageReference \"mapbox-maps-ios\" */,", 1)]:
        if text.count(needle) != count:
            raise SystemExit(f"inject_map_underlay: {needle!r} appears {text.count(needle)} times, not {count}")
    if "packageProductDependencies" in text.split("isa = PBXProject;")[1]:
        raise SystemExit("inject_map_underlay: package products ended up outside the app target")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, required=True, help="path to sensen.xcodeproj")
    args = parser.parse_args()
    project = args.project.resolve()
    app_dir = project.parent / "sensen"
    if not app_dir.is_dir():
        raise SystemExit(f"inject_map_underlay: no app sources at {app_dir}")
    # SEN-C-890: the package never asks for location (q(319)); a MapUnderlay that does stops the build.
    if re.search(r"\bCLLocationManager\b|request\w*Authorization|startUpdatingLocation", (HERE / "MapUnderlay.swift").read_text()):
        raise SystemExit("inject_map_underlay: MapUnderlay.swift asks for location; the package must answer LOC|denied")
    for name in FILES:
        shutil.copyfile(HERE / name, app_dir / name)
    for name in MODELS:
        shutil.copyfile(MINIATURES / f"{name}.glb", app_dir / f"gensen_mini_{name}.glb")
    pbxproj = project / "project.pbxproj"
    text = pbxproj.read_text()
    if "MapUnderlay.swift" not in text:
        text = inject(text)
        pbxproj.write_text(text)
    check(text)
    print(f"MapUnderlay, its parcel layers and MapboxMaps {MAPBOX_MINIMUM}+ injected into {project}")


if __name__ == "__main__":
    main()
