#!/usr/bin/env bash
# 重建 iOS 工程：导出 Xcode 工程（project-only）并注入地图垫底层。
# 注入物：G3Spike.mm（启动引导）+ MapUnderlay.swift（Mapbox 垫底 + UDP 桥）
#        + AppleSignIn.swift（Sign in with Apple 桥 + entitlement，见 inject_apple_sign_in.py）
#        + Mapbox SPM 依赖（mapbox-maps-ios 11.x）。
# 前置：Godot 4.7.2 + iOS 导出模板；Xcode 已登录 Apple ID（免费个人团队即可，
# 首次在 Xcode 打开工程选一次 Team 拿到 TEAM_ID，之后全程命令行）。
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
cd "$REPO_ROOT"

mkdir -p build/ios
# 编辑器导出结束时不关共享 adb 服务（C-210；工程里有可运行的安卓预设，iOS 导出也会关）。
python3 -I tools/godot_keep_adb_settings.py godot
godot --headless --path . --export-debug "iOS" build/ios/sensen.ipa

# The native map's files and Mapbox's SwiftPM package (SEN-C-884: the same injector as dynamic_farm_ios_export.sh).
python3 -B tools/ios/inject_map_underlay.py --project build/ios/sensen.xcodeproj

python3 tools/ios/inject_apple_sign_in.py --project build/ios/sensen.xcodeproj

cat <<'TIP'
构建装机（TEAM_ID：Xcode 选过一次 Team 后可从 pbxproj grep DEVELOPMENT_TEAM）：
  cd build/ios && xcodebuild -project sensen.xcodeproj -scheme sensen -configuration Debug \
    -destination 'generic/platform=iOS' -derivedDataPath dd-dev -allowProvisioningUpdates \
    DEVELOPMENT_TEAM=<TEAM_ID> CODE_SIGN_STYLE=Automatic build
  xcrun devicectl device install app --device <UDID> dd-dev/Build/Products/Debug-iphoneos/sensen.app
  xcrun devicectl device process launch --device <UDID> com.sensen.mapg3
TIP
