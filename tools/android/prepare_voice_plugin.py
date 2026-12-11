#!/usr/bin/env python3
"""Install tracked voice sources into Godot's ignored Android build template."""
from pathlib import Path
import shutil

from dynamic_farm_export import VOICE_OPTIONAL_FEATURES
from permission_activity import install as install_permission_activity

ROOT = Path(__file__).resolve().parents[2]
PERMISSIONS = ('RECORD_AUDIO', 'MODIFY_AUDIO_SETTINGS', 'BLUETOOTH_CONNECT')


def voice_manifest(s):
    """The build template's manifest with the voice permissions, the plugin entry and (SEN-C-740) the hardware the
    permissions imply marked not required: RECORD_AUDIO implies a microphone and LiveKit audioswitch's BLUETOOTH
    (maxSdkVersion 30, merged from its library manifest) Bluetooth, which Play would require of every device. Idempotent."""
    for permission in PERMISSIONS:
        value = 'android.permission.' + permission
        if 'android:name="' + value + '"' not in s:
            s = s.replace('    <application\n', f'    <uses-permission android:name="{value}" />\n\n    <application\n', 1)
    for feature in VOICE_OPTIONAL_FEATURES:
        if 'android:name="' + feature + '"' not in s:
            s = s.replace('    <application\n',
                          f'    <uses-feature android:name="{feature}" android:required="false" />\n\n    <application\n', 1)
    if 'org.godotengine.plugin.v2.GodotVoice' not in s:
        s = s.replace('        <!-- Godot v2', '        <meta-data android:name="org.godotengine.plugin.v2.GodotVoice"\n            android:value="com.sensen.voice.GodotVoicePlugin" />\n\n        <!-- Godot v2', 1)
    return s


def main():
    build = ROOT / 'android/build'
    if not (build / 'build.gradle').exists():
        raise SystemExit('Install the Godot Android build template first.')
    target = build / 'src/main/java/com/sensen/voice'
    target.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(ROOT / 'native/voice/android/GodotVoicePlugin.kt', target / 'GodotVoicePlugin.kt')
    p = build / 'build.gradle'
    s = p.read_text()
    if "https://jitpack.io" not in s:
        s = s.replace('        mavenCentral()\n', '        mavenCentral()\n        maven { url "https://jitpack.io"; content { includeGroup "com.github.davidliu" } }\n', 1)
    marker = '    // Sensen party voice: official SDK, pinned for reproducible builds.\n'
    if marker not in s:
        s = s.replace('dependencies {\n', 'dependencies {\n' + marker + '    implementation "io.livekit:livekit-android:2.28.2"\n', 1)
    p.write_text(s)
    p = build / 'src/main/AndroidManifest.xml'
    s = voice_manifest(p.read_text())
    if any(f'android:name="{feature}" android:required="false"' not in s for feature in VOICE_OPTIONAL_FEATURES):
        raise SystemExit('AndroidManifest.xml: a voice hardware feature is declared required or could not be added.')
    p.write_text(s)
    install_permission_activity(build)  # the microphone is asked for there, never through GodotActivity (SGODOT-349)
    print('GodotVoice Android sources and SDK prepared')


if __name__ == '__main__':
    main()
