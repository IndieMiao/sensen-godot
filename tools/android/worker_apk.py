#!/usr/bin/env python3
"""Generate the worker's unsigned APK preset or read back a worker/service APK."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import zipfile

from check_export_inputs import check_names
import dynamic_farm_export as farm


def require(condition, message):
    if not condition:
        raise ValueError(message)


def worker_preset(text, variant='android', local_qa=False):
    # Godot config values aren't INI strings (e.g. PackedStringArray, dictionaries).
    # Preserve their encoding; take only the named non-store preset and its options.
    # local_qa (SEN-C-758): the internal package for a local QA server, with x86_64 beside arm64-v8a. Only this staged
    # preset changes; export_presets.cfg and every other package keep their architectures.
    require(variant in farm.VARIANTS, 'unknown package variant')
    require(not local_qa or variant == 'dynamic-farm-internal', 'the local QA package is an internal package')
    matches = [b for b in re.split(r'(?m)(?=^\[preset\.\d+\]$)', text)
               if 'name="Android"' in b.splitlines()]
    require(len(matches) == 1, 'expected one Android preset')
    header, options = re.split(r'(?m)^\[preset\.\d+\.options\]$', matches[0])
    require('platform="Android"' in header.splitlines() and
            {'gradle_build/use_gradle_build=true', 'gradle_build/export_format=0',
             'gradle_build/gradle_build_directory=""', 'gradle_build/android_source_template=""',
             'custom_template/release=""'} <= set(options.splitlines()),
            'expected a Gradle APK preset')
    require(not re.search(r'(?mi)^keystore/', options), 'unexpected signing configuration in preset')

    def value(pattern):
        values = re.findall(pattern, options, re.M)
        require(len(values) == 1, 'missing or ambiguous APK identity')
        return values[0]

    if variant != 'android':
        header, options = farm.staged_preset(header, options, variant)
    header = farm.excluded_preset(header, variant)
    if local_qa:
        for abi in farm.GODOT_ABIS:
            enabled = 'true' if abi in farm.LOCAL_QA_ABIS else 'false'
            options, count = re.subn(rf'^architectures/{re.escape(abi)}=(?:true|false)$',
                                     f'architectures/{abi}={enabled}', options, flags=re.M)
            require(count == 1, 'missing or ambiguous architecture: ' + abi)
    identity = dict(package=value(r'^package/unique_name="([a-zA-Z0-9_.]+)"$'),
                    version_code=value(r'^version/code=(\d+)$'), version_name=value(r'^version/name="([^"\n]+)"$'))
    options, count = re.subn(r'^package/signed=(?:true|false)$', 'package/signed=false', options, flags=re.M)
    require(count == 1, 'missing or ambiguous package/signed')
    header = re.sub(r'^\[preset\.\d+\]', '[preset.0]', header)
    header, count = re.subn(r'^runnable=(?:true|false)$', 'runnable=false', header, flags=re.M)
    require(count == 1, 'missing or ambiguous runnable flag')
    header = re.sub(r'^export_path=.*$', 'export_path=""', header, flags=re.M)
    return header + '[preset.0.options]' + options, identity


def checked_output(args):
    p = subprocess.run(args, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    require(p.returncode == 0, f'{Path(args[0]).name} failed')
    return p.stdout


def signer_digests(certs):
    """The certificate SHA-256 digests `apksigner verify --print-certs` lists, one per signer line.

    SEN-C-881: build-tools 36 names a signer "Signer #1", 37 names it by the scheme it verified with ("V3.0 Signer:",
    "V2 Signer:", "V1 Signer:"). Any other certificate digest line (key rotation's "(minSdkVersion=...)" signers, an
    unknown future format) yields a non-digest entry, so it can never compare equal to one approved signer.
    """
    digests = []
    for line in certs.splitlines():
        if 'certificate SHA-256 digest:' not in line:
            continue
        found = re.fullmatch(r'(?:Signer #\d+|V\d+(?:\.\d+)? Signer:) certificate SHA-256 digest: ([a-fA-F0-9]{64})',
                             line.rstrip('\r'))
        digests.append(found[1].lower() if found else None)
    return digests


def native_abis(names):
    """The ABIs an APK carries native libraries for (lib/<abi>/...)."""
    return sorted({n.split('/')[1] for n in names if n.startswith('lib/') and n.count('/') >= 2})


def inspect_zip(apk, unsigned, variant='android', local_qa=False):
    with apk.open('rb') as f, zipfile.ZipFile(f) as z:
        names = z.namelist()
        check_names(names)  # Must precede any member I/O, including CRC verification.
        require(len(names) == len(set(names)), 'duplicate ZIP entries')
        # SEN-C-758: x86_64 only in the local QA package, which carries arm64-v8a too; each ABI with every library.
        abis = farm.LOCAL_QA_ABIS if local_qa else farm.ABIS
        found = native_abis(names)
        require(found == sorted(abis), f'native ABIs {found}, expected {sorted(abis)}')
        required = {'AndroidManifest.xml', 'classes.dex', 'assets/project.binary', 'assets/mapbox_token.txt',
                    *(f'lib/{abi}/{library}' for abi in abis for library in farm.NATIVE_LIBRARIES)}
        if variant != 'android':
            required.update('assets/' + path for path in farm.RAW_FILES)
            for scene in ('dynamic_farm_map', 'dynamic_farm_host', 'dynamic_farm'):
                path = f'assets/scenes/dynamic_farm/{scene}.tscn'
                require(path in names or path + '.remap' in names, 'missing dynamic farm scene: ' + scene)
        require(required <= set(names), 'missing Android, Godot or plugin payload')
        # On-demand packs reach players as downloads only (SEN-C-429).
        require(not farm.on_demand_entries(names), 'on-demand pack content in a package')
        if unsigned:
            require(not any(re.match(r'^META-INF/(?:[^/]+\.(?:SF|RSA|DSA|EC)|SIG-[^/]+)$', n, re.I)
                            for n in names), 'JAR signature metadata present')
            f.seek(z.start_dir - 16)
            require(f.read(16) != b'APK Sig Block 42', 'APK Signing Block present')
        require(z.testzip() is None, 'corrupt ZIP entry')
        config = farm.exported_config(farm.project_settings(z.read('assets/project.binary')), variant, local_qa)
        config['abis'] = list(abis)
        if variant == 'dynamic-farm-release':
            # C-422: the old content the dynamic farm cannot reach is really left out.
            config['release_exclusion'] = farm.release_exclusion(names, z.read)
        return config


def inspect(apk, identity, build_tools, signer=None, variant='android', commit=None, local_qa=False):
    config = inspect_zip(apk, signer is None, variant, local_qa)
    checked_output([build_tools / 'zipalign', '-c', '-P', '16', '4', apk])
    badging = checked_output([build_tools / 'aapt', 'dump', 'badging', apk])
    found = re.search(r"^package: name='([^']+)' versionCode='(\d+)' versionName='([^']+)'", badging, re.M)
    require(found and found.groups() == (identity['package'], identity['version_code'], identity['version_name']),
            'manifest and export preset identity differ')
    if variant != 'android':
        # SEN-C-749: the versionCode the client sends (x-df-version) is the package's own.
        require(config.get('version_code') == int(identity['version_code']),
                'staged version code differs from the manifest versionCode')
    # The manifest's permissions, for the record (the Play data safety form, C-272).
    permissions = sorted(set(re.findall(r"^uses-permission: name='([^']+)'", badging, re.M)))
    # And the hardware it lists as not required (SEN-C-740: Play's device filter).
    optional_features = sorted(set(re.findall(r"^\s*uses-feature-not-required: name='([^']+)'", badging, re.M)))
    if variant != 'android':
        forbidden = sorted(set(permissions) & set(farm.FARM_FORBIDDEN_PERMISSIONS))
        require(not forbidden, 'permission not used by the dynamic farm: ' + ', '.join(forbidden))
        # SEN-C-542: the voice team's microphone (asked at the first Mic on), audio routing and Bluetooth headsets.
        missing = sorted(set(farm.FARM_VOICE_PERMISSIONS) - set(permissions))
        require(not missing, 'voice permission missing from a dynamic farm package: ' + ', '.join(missing))
        # SEN-C-740: LiveKit audioswitch's BLUETOOTH stays limited to Android 11 and earlier.
        for name, max_sdk in farm.FARM_VOICE_PERMISSION_MAX_SDK.items():
            lines = re.findall(r"^uses-permission: name='" + re.escape(name) + r"'(.*)$", badging, re.M)
            require([re.findall(r"\bmaxSdkVersion='(\d+)'", rest) for rest in lines] == [[max_sdk]],
                    f'voice permission {name} not limited to maxSdkVersion {max_sdk}')
        # SEN-C-740 (C-737#27): the microphone and Bluetooth the voice permissions imply are not required, or Play would
        # hide the package from devices without them.
        required = set(re.findall(r"^\s*uses-feature: name='([^']+)'", badging, re.M))
        optional = set(re.findall(r"^\s*uses-feature-not-required: name='([^']+)'", badging, re.M))
        for feature in farm.VOICE_OPTIONAL_FEATURES:
            require(feature in optional and feature not in required,
                    'voice hardware not marked not required in a dynamic farm package: ' + feature)
    if signer is not None:
        require(re.fullmatch(r'[0-9a-fA-F]{64}', signer), 'expected approved signer SHA-256')
        certs = checked_output([build_tools / 'apksigner', 'verify', '--verbose', '--print-certs', apk])
        require(signer_digests(certs) == [signer.lower()], 'unexpected APK signer')
    h = hashlib.sha256()
    with apk.open('rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            h.update(block)
    result = dict(identity, bytes=apk.stat().st_size, sha256=h.hexdigest(), signer_sha256=signer, config=config,
                  permissions=permissions, optional_features=optional_features)
    if commit is not None and variant in farm.FILE_PREFIXES:
        # The name to deliver this APK under (C-142: no "sensen" in what players download).
        result['filename'] = farm.apk_filename(variant, identity['version_name'], identity['version_code'], commit,
                                               signer is not None, local_qa)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--presets', type=Path, required=True, help='preset file from the source revision')
    parser.add_argument('--variant', choices=farm.VARIANTS, default='android')
    parser.add_argument('--local-qa', action='store_true',
                        help='SEN-C-758: the internal package at a local QA server, with x86_64 beside arm64-v8a')
    cmd = parser.add_subparsers(dest='cmd', required=True)
    cmd.add_parser('generate').add_argument('destination', type=Path)
    cmd.add_parser('check-unsigned').add_argument('apk', type=Path)
    check = cmd.add_parser('verify')
    check.add_argument('apk', type=Path)
    check.add_argument('--build-tools', type=Path, required=True)
    check.add_argument('--signer-sha256', help='only for the C-500 result; must come from the approved identity')
    check.add_argument('--source-commit', help='source commit; adds the delivered file name of a dynamic farm APK')
    a = parser.parse_args()
    preset, identity = worker_preset(a.presets.read_text(), a.variant, a.local_qa)
    if a.cmd == 'generate':
        with a.destination.open('x') as f:
            f.write(preset)
    elif a.cmd == 'check-unsigned':
        inspect_zip(a.apk, True, a.variant, a.local_qa)
    else:
        print(json.dumps(inspect(a.apk, identity, a.build_tools, a.signer_sha256, a.variant, a.source_commit,
                                 a.local_qa), sort_keys=True))


if __name__ == '__main__':
    try:
        main()
    except (OSError, ValueError, zipfile.BadZipFile) as exc:
        raise SystemExit(str(exc))
