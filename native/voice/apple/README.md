# Apple voice bridge

`VoiceBridge.swift` implements the Android plugin's (`native/voice/android/GodotVoicePlugin.kt`) commands and events as JSON on LiveKit Swift 2.17.0: microphone permission and presence checks, main-actor room lifecycle, nothing subscribed by itself (everyone not blocked while listening, `connect_voice` taking the first Sound), per-person Mute (volume) and Block (subscription and LiveKit's subscription permissions), serialized microphone changes, listening/speaker control and a native lease watchdog. The game's own audio session is put back after each room and never deactivated under Godot.

Two entry points: the C ABI (`sensen_voice_command`, `sensen_voice_set_event_callback`; registration is synchronous so an engine adapter can safely detach) and `SensenVoice` for Swift callers (`command`, `setEventHandler`, `capabilities`, `microphoneAllowed`, `hasMicrophone`).

SEN-C-886: the iOS game uses it through `tools/ios/GodotVoiceIOS.swift`, the loopback UDP side of `modules/net/voice_backend_ios.gd`. `tools/ios/inject_voice.py` (run by `tools/ios/dynamic_farm_ios_export.sh`) copies this package beside the exported Xcode project as a local Swift package, links and embeds its library, and builds in the UDP side; `tools/ios/inject_store_config.py` writes the microphone's purpose strings (en, zh-Hans). Xcode fetches LiveKit and its WebRTC and uniffi frameworks from GitHub at the first build.

Build alone with `swift build --package-path native/voice/apple`. `SENSEN_LIVEKIT_SWIFT_SOURCE` optionally points to a local checkout.

No API secret belongs in this library. It accepts only short-lived per-player grants from the game backend.
