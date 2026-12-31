#!/usr/bin/env python3
"""Tie GN outputs to the patch set; match the installed APK and running isolate."""
import hashlib
import json
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import time
import zipfile

ABIS = {'android-arm64': 'arm64-v8a', 'android-x64': 'x86_64', 'android-arm': 'armeabi-v7a'}
PACKAGE = 'app.kumaanime'
PINS = dict(line.split('=', 1) for line in
            (Path(__file__).resolve().parents[1] / 'configs/revisions.env').read_text().splitlines() if '=' in line)


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def sha(path):
    with path.open('rb') as file:
        h = hashlib.sha256()
        for chunk in iter(lambda: file.read(1024 * 1024), b''):
            h.update(chunk)
        return h.hexdigest()


def identity(data, marker):
    require(marker.encode() in data, 'Missing Kuma isolate marker')
    # AGP may strip sections. The linker build ID in PT_NOTE survives stripping.
    require(data[:4] == b'\x7fELF' and data[5] == 1, 'Expected little endian ELF')
    wide = data[4] == 2
    phoff = struct.unpack_from('<Q' if wide else '<I', data, 32 if wide else 28)[0]
    step, count = struct.unpack_from('<HH', data, 54 if wide else 42)
    for i in range(count):
        pos = phoff + i * step
        if struct.unpack_from('<I', data, pos)[0] != 4:
            continue
        start, size = struct.unpack_from('<Q16xQ' if wide else '<I8xI', data, pos + (8 if wide else 4))
        end = start + size
        while start + 12 <= end:
            namesz, descsz, kind = struct.unpack_from('<III', data, start)
            start += 12
            name = data[start:start + namesz]
            start += (namesz + 3) & ~3
            if name == b'GNU\0' and kind == 3 and descsz and start + descsz <= end:
                return data[start:start + descsz].hex()
            start += (descsz + 3) & ~3
    return 'sha256:' + hashlib.sha256(data).hexdigest()


def inventory(out, platform, mode, overlay, marker):
    paths = ['args.gn']
    result = dict(platform=platform, mode=mode, overlay=overlay, marker=marker)
    gn = dict(re.findall(r'^(\w+) = "([^"]+)"$', (out / 'args.gn').read_text(), re.M))
    expected = dict(engine_version=PINS['FLUTTER_SHA'], content_hash=PINS['ENGINE_CONTENT'],
                    dart_version=PINS['DART_SHA'], skia_version=PINS['SKIA_SHA'], flutter_runtime_mode=mode)
    if platform in ABIS:
        expected.update(target_os='android', target_cpu=platform.removeprefix('android-'))
    elif platform.startswith('ios'):
        expected['target_os'] = 'ios'
    else:
        expected['target_os'] = {'darwin': 'mac', 'linux': 'linux'}[sys.platform]
        expected['target_cpu'] = 'arm64' if os.uname().machine == 'arm64' else 'x64'
    for key, value in expected.items():
        require(gn.get(key) == value, f'{out}: expected {key}={value}')
    if platform == 'host':
        require((out / 'dart-sdk/version').read_text().strip() == PINS['DART_VERSION'], 'Wrong host Dart SDK')
        paths += ['dart-sdk/version', 'dart-sdk/bin/dart', 'dart-sdk/bin/dartaotruntime', 'dart-sdk/bin/snapshots/frontend_server_aot.dart.snapshot',
                  'gen/dart-pkg/sky_engine/pubspec.yaml', 'impellerc', 'font-subset', 'asset_signer']
    else:
        paths.append('flutter_patched_sdk/platform_strong.dill')
        if mode == 'debug':
            paths += ['gen/flutter/lib/snapshot/vm_isolate_snapshot.bin', 'gen/flutter/lib/snapshot/isolate_snapshot.bin']
        else:
            name = 'gen_snapshot' if platform in ABIS else 'gen_snapshot_arm64'
            snapshot = next((p / name for p in [out, out / 'universal', *out.glob('clang_*')]
                             if os.access(p / name, os.X_OK)), None)
            require(snapshot, f'Missing {name} in {out}')
            paths.append(str(snapshot.relative_to(out)))
    if platform in ABIS:
        abi = ABIS[platform]
        native = abi.replace('-', '_') + '_' + mode
        for stem in (native, 'flutter_embedding_' + mode):
            paths += [stem + '.' + suffix for suffix in ('jar', 'pom', 'maven-metadata.xml')]
        with zipfile.ZipFile(out / (native + '.jar')) as jar:
            result['binary'] = identity(jar.read(f'lib/{abi}/libflutter.so'), marker)
        hardened = 'flutter_custom_asset_hardened = true' in (out / 'args.gn').read_text()
        require(hardened == out.name.endswith('_packed'), 'Unexpected hardened mode')
        if hardened:
            result['public_key'] = sha(Path(os.environ['KUMA_PUBLIC_KEY']))
    elif platform.startswith('ios'):
        paths.append('Flutter.framework/Flutter')
        require(marker.encode() in (out / paths[-1]).read_bytes(), 'Stock Flutter.framework')
        frameworks = list((out / 'Flutter.xcframework').glob('*/Flutter.framework/Flutter'))
        require(len(frameworks) == 1 and marker.encode() in frameworks[0].read_bytes(), 'Wrong Flutter.xcframework')
        paths.append(str(frameworks[0].relative_to(out)))
    result['files'] = {name: sha(out / name) for name in paths}
    return result


def apk_check(apk, abi, marker, expected, packed):
    with zipfile.ZipFile(apk) as archive:
        libraries = [n for n in archive.namelist() if n.endswith('/libflutter.so')]
        require(libraries == [f'lib/{abi}/libflutter.so'], f'Wrong engine ABI: {libraries}')
        actual = identity(archive.read(libraries[0]), marker)
        require(actual == expected, f'APK engine mismatch: {actual} != {expected}')
        require((f'lib/{abi}/libpayload.so' in archive.namelist()) == packed, 'Unexpected payload state')
    print(f'APK {abi} Kuma engine: {actual}')


def runtime(apk, serial, marker):
    def adb(*args):
        return subprocess.check_output(['adb', '-s', serial, 'shell', *args], text=True).strip()
    path = next((line.removeprefix('package:') for line in adb('pm', 'path', PACKAGE).splitlines()
                 if line.endswith('/base.apk')), None)
    require(path, 'No installed base APK')
    require(adb('sha256sum', path).split()[0] == sha(apk), 'Installed APK differs from verified APK')
    pid = adb('pidof', '-s', PACKAGE)
    require(pid.isdigit(), 'No running Nova process')
    deadline = time.monotonic() + 20
    while marker not in adb('logcat', '-d', '--pid=' + pid, '-s', 'KumaEngine:I'):
        require(time.monotonic() < deadline and adb('pidof', '-s', PACKAGE) == pid,
                'No Kuma isolate log for current PID')
        time.sleep(0.5)
    require(adb('pidof', '-s', PACKAGE) == pid, 'Nova process changed after launch')
    print(f'{serial}: installed APK SHA-256 matches, pid={pid}, {marker}')


def main():
    action, directory, platform, mode, overlay, marker, *rest = sys.argv[1:]
    out = Path(directory)
    manifest = out / '.kuma-build'
    require(action in ('record', 'check', 'apk', 'runtime'), 'Invalid artifact command')
    if action != 'record':
        require(manifest.is_file(), f'No completed Kuma build: {out}')
    info = inventory(out, platform, mode, overlay, marker)
    if action == 'record':
        manifest.write_text(json.dumps(info, sort_keys=True, indent=2) + '\n')
        print(f'Recorded {manifest}')
        return
    require(json.loads(manifest.read_text()) == info, f'Stale or mismatched artifacts: {out}')
    if action in ('apk', 'runtime'):
        apk = Path(rest[0])
        apk_check(apk, ABIS[platform], marker, info['binary'], out.name.endswith('_packed'))
        if action == 'runtime':
            runtime(apk, rest[1], marker)


if __name__ == '__main__':
    main()
