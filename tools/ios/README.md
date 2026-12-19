# iOS 发布与真机工具

后续 iOS / TestFlight 自动化先读 [已验证流程与故障处理](../../docs/qa/ios-testflight-automation.md)。其中记录了 CLI 报 `No Accounts`、但 GUI 仍已登录时的 Organizer 回退方式，以及地图黑屏回归、实际 IPA 检查和当前设备数据保留要求。

| 工具 | 用途 |
| --- | --- |
| [prepare_ios_signing.py](prepare_ios_signing.py) | 为 Godot 导出工程设置团队、bundle、版本、自动签名、定位用途说明，以及导出/上传 ExportOptions；参数见 `--help` |
| [flatten_app_icons.swift](flatten_app_icons.swift) | 去除导出 AppIcon 的 alpha 通道，保留已有图像内容 |
| [create_device_ui_project.rb](create_device_ui_project.rb) | 生成独立 XCTest UI runner 工程；输入输出目录和团队 ID |
| [MapUnderlay.swift](MapUnderlay.swift) | iOS 原生地图桥，含 listener 失败恢复及前台窗口处理 |
| [ParcelMapController.swift](ParcelMapController.swift) | 动态农场地块层（安卓 ParcelMapController.kt 的孪生）：选地块、归属颜色、高亮、3D 楼和地块小模型、起步区（SEN-C-885） |
| [ParcelPayload.swift](ParcelPayload.swift) | 地块层的数据检查、颜色和表达式（只依赖 Foundation）；[test_parcel_payload.sh](test_parcel_payload.sh) 在 Mac 上编译运行 [ParcelPayloadTests.swift](ParcelPayloadTests.swift) |
| [AppleSignIn.swift](AppleSignIn.swift) | Sign in with Apple 原生桥（回环 UDP 46465），由 G3Spike.mm 拉起 |
| [inject_apple_sign_in.py](inject_apple_sign_in.py) | 把 AppleSignIn.swift 编入导出工程并加 `com.apple.developer.applesignin` entitlement；须在 MapUnderlay 注入之后跑，可重复执行 |
| [JourneyDeviceUITests.swift](../../tests/ios/JourneyDeviceUITests.swift) | 真机截图、基础地图手势和隔离地图恢复回归；`testScriptedSteps` 也驱动模拟器登录 |
| [inject_voice.py](inject_voice.py) | 组队语音（SEN-C-886）：把 `native/voice/apple` 作为本地 Swift 包接进导出工程并嵌入，编入 [GodotVoiceIOS.swift](GodotVoiceIOS.swift)（`voice_backend_ios.gd` 的回环 UDP 46467 另一端）、[GodotVoiceBoot.m](GodotVoiceBoot.m) 和 [NativeBridgeKey.swift](NativeBridgeKey.swift)；麦克风用途说明由 `inject_store_config.py` 写 |
| [dynamic_farm_ios_export.sh](dynamic_farm_ios_export.sh) | 动态农场导出 Xcode 工程：默认正式包（app.gensen.maps，TestFlight 用）；`--internal <C-38 测试服地址>` 导出 internal 包（app.gensen.maps.internal，只连测试服，只给模拟器用） |
| [dynamic_farm_ios_simulator.sh](dynamic_farm_ios_simulator.sh) | 把 internal 导出装到一台新建的 iOS 模拟器上启动并截图；`--sign-in <账号键>` 用测试号邮箱登录、截地图页和个人页、再退出登录 |

## 动态农场 iOS 包在模拟器上跑（SEN-C-883）

在 mac-mini（Xcode 26.6、iOS 18.6 模拟器运行时、Godot 4.7.2 和 4.7.2 iOS 导出模板）上，两个输出目录都要放在仓库外的新路径：

```sh
CARDIGAN_MAPBOX_PUBLIC_FILE=/Users/cg_sensen/.config/sensen-godot/mapbox_token.txt \
  tools/ios/dynamic_farm_ios_export.sh --internal https://aliyun-sh-plane.taildf0ff5.ts.net:8443/v1 "$TMPDIR/ios-export"
GEM_HOME=<装了 xcodeproj 的目录> tools/ios/dynamic_farm_ios_simulator.sh --sign-in first "$TMPDIR/ios-export" "$TMPDIR/ios-sim"
```

- Godot 4.7.2 模板里模拟器用的 libgodot.a 只有 x86_64，所以按 x86_64 编，在 Apple 芯片上经 Rosetta 跑。
- `--sign-in` 的账号键取自受管文件 `journey-test-accounts.json`（`JOURNEY_TEST_ACCOUNTS_FILE` 可改路径），用哪个号按项目记忆 test-accounts 由 PM 点名；账号只经测试进程的环境变量传入，输出目录只留截图和 `simulator.json`。
- 登录界面的点击位置按 iPhone 16（393×852 pt）写死；换机型（`IOS_SIM_DEVICE`）或运行时（`IOS_SIM_RUNTIME`）要先看截图核对。
- 生成 UI 测试工程要 Ruby 的 xcodeproj gem，可装在私有目录：`GEM_HOME=<目录> gem install --no-document xcodeproj`。
- 导出工程带组队语音（SEN-C-886），第一次构建时 Xcode 从 GitHub 取 LiveKit 及其 WebRTC、uniffi 框架；直连 GitHub 慢的机器给 xcodebuild 设 `https_proxy`。
- 导出工程带 Sign in with Apple（SEN-C-892，正式包和 internal 包都有）。模拟器构建用 ad hoc 签名（不要团队和证书），权限才生效；不签名时点“Sign in with Apple”立即报失败。模拟器没登录 Apple 账号时，弹出系统的“Sign in to your Apple Account”框。
- 模拟器跑完即删除，`--keep` 保留。
- 已知问题（SEN-C-893）：模拟器长时间运行（约 1 小时，多次进出农场、重登后停在个人页或设置页）会 SIGSEGV 闪退，崩在苹果软件 OpenGL 渲染器内部（GLRendererFloat / GLEngine 光栅化）。Godot 4.7.2 的模拟器模板没有 Metal 和 Vulkan，只能走苹果已弃用的软件 OpenGL ES（启动日志里是 Apple Software Renderer）；真机用 Metal，不走这条路。模拟器上的长流程要分段测，长会话要在真机上验证。
- `IOS_SIM_WALK` 换掉登录后的拖动和缩放步骤（同样的 `tap:` `wait:` `shot:` `drag:` `pinch:`，最后回到地图页），用来点地块、进农场再回来（SEN-C-885）。
- 地块层（SEN-C-885）：与安卓同样的图层、颜色和查询结果；方案 B 的城市楼（C-716 CityBuildings.kt）没有移植，倾斜时显示灰色 3D 楼，和安卓不带城市时一样。地块小模型（`assets/dynamic_farm/map_miniatures/*.glb`）由 inject_map_underlay.py 打进 App，名为 `gensen_mini_<名>.glb`。

`setup_ios_g3.sh` 是旧地图 PoC 导出入口；当前应用身份及签名元数据应按上述准备工具和发布流程重新核对。

本次成功交付记录：[iOS 黑屏修复与 TestFlight build 3](../../docs/qa/ios-map-black-2026-09-25.md)。上传回退曾借助本次 `output/` 下的单步 GUI 驱动完成；目前这些工具尚未组成通用无人值守发布器。
