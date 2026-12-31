#!/usr/bin/env python3
"""Build Backend A from the variant's current Flutter outputs; verify the signed APK."""
import argparse
import base64
import hashlib
import json
import mmap
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from zipfile import BadZipFile, ZIP_DEFLATED, ZIP_STORED, ZipFile

from artifacts import ABIS, PINS, identity, require, sha

ROOT = Path(__file__).resolve().parents[2]
TARGETS = {
    'arm64-v8a': ('aarch64-linux-android24', 2, 183),
    'x86_64': ('x86_64-linux-android24', 2, 62),
    'armeabi-v7a': ('armv7a-linux-androideabi24', 1, 40),
}
WORLD_DIR = Path('assets/nova_world')
WORLD = {str(WORLD_DIR / name) for name in ('index.html', 'game.js', 'style.css', 'licenses.txt')}
MANIFESTS = {'AssetManifest.bin', 'FontManifest.json', 'NativeAssetsManifest.json'}
ASSET_LITERAL = re.compile(rb'assets/[A-Za-z0-9_./-]+\.(?:png|jpg|jpeg|webp|json|bin|svg|frag|js|html|ttf|otf|mp3|aac|mp4)')


def setting(name):
    path = Path(os.environ.get(name, ''))
    require(path.is_absolute() and path.exists(), f'{name} must be an existing absolute path')
    return path.resolve()


def run(*args, **kwargs):
    result = subprocess.run(args, **kwargs)
    # Do not include signer arguments in Gradle error logs.
    require(result.returncode == 0, f'{Path(args[0]).name} failed ({result.returncode})')
    return result.stdout


def excluded(path):
    name = path.name.lower()
    asset = '/' + path.as_posix().lower()
    return (name in {'keys.json', 'key.properties', 'local.properties', 'owner.jpg', 'installer_artwork.png',
                     'google-services.json', 'payload.bin', 'payload_meta.json', 'kernel_blob.bin',
                     'vm_snapshot_data', 'isolate_snapshot_data'} or '/.env' in asset or
            name.endswith(('.apk', '.symbols', '.kuma', '.jks', '.keystore', '.pem', '.p12', '.ed25519',
                           '.ed25519-private', '.key')) or
            '/.kuma/' in asset or '/assets/config/' in asset or
            '/assets/decorations/' in asset or '/assets/cosmetics/' in asset or
            '/assets/profile_effects/' in asset or '/assets/nameplates/' in asset or
            ('/assets/img/' in asset and '/assets/img/profile_decorations/' not in asset and
             asset != '/assets/img/nova-2027-mobile.webp' and
             not re.search(r'/assets/img/(?:bunny|greetings)/[a-z0-9_-]+\.webp$', asset)))


def world_document(folder):
    # AssetManager cannot see FEAP. Link the offline document once at build time;
    # the WebView gets only this document and CSP permits exactly the bundled game.
    html = (folder / 'index.html').read_bytes()
    script = (folder / 'game.js').read_bytes().replace(b'\r\n', b'\n').replace(b'\r', b'\n')
    style = (folder / 'style.css').read_bytes()
    require(script and style and not re.search(rb'</script', script, re.I)
            and not re.search(rb'</style', style, re.I), 'Unsafe or empty Nova World bundle')
    digest = base64.b64encode(hashlib.sha256(script).digest())
    replacements = (
        (b"script-src 'self' file:", b"script-src 'sha256-" + digest + b"'"),
        (b"style-src 'self' file:", b'style-src'),
        (b'<script src="game.js" defer></script>', b''),
        (b'<link rel="stylesheet" href="style.css" />', b'<style>' + style + b'</style>'),
        (b'</body>', b'<script>' + script + b'</script></body>'),
    )
    for original, linked in replacements:
        require(html.count(original) == 1, 'Unexpected Nova World template; update the offline linker')
        html = html.replace(original, linked)
    return html


def stage_assets(args, stage):
    # Flutter syncs the whole intermediate directory, which may include stale, undeclared files.
    outputs, sep, _ = args.depfile.read_text().partition(': ')
    require(sep, 'Invalid flutter_build.d')
    generated = args.depfile.parent / 'flutter_assets'
    merged = args.assets.resolve()
    args.assets_out.mkdir(parents=True, exist_ok=True)
    staged = set()
    world = set() if args.godot else WORLD
    require((merged / 'nova_world.pck').is_file() == args.godot, 'Wrong Nova World engine in merged assets')
    for item in re.findall(r'(?:\\ |\S)+', outputs):
        src = Path(item.replace('\\ ', ' '))
        if not src.is_relative_to(generated):
            continue
        path = src.relative_to(generated)
        require('..' not in path.parts, 'Unsafe Flutter output')
        if excluded(path) or (args.godot and path.is_relative_to('assets/nova_world')):
            continue
        key = path.as_posix()
        source = merged / 'flutter_assets' / path
        require(source.is_file() and source.resolve() == source,
                f'Missing or linked Flutter asset: {path}')
        staged.add(key)
        if key in WORLD and path.name != 'licenses.txt':
            continue
        target = stage / path
        target.parent.mkdir(parents=True, exist_ok=True)
        os.link(source, target)
    require((world | MANIFESTS) <= staged, 'Incomplete release assets: missing manifests or Nova World')
    require('assets/img/Nova-2027-Mobile.webp' in staged, 'Missing Nova 2027 banner in release payload')
    seasonal = {f'assets/seasonal/badges/{i:02d}.webp' for i in range(1, 113)}
    seasonal.update({'assets/seasonal/calendar.json', 'assets/seasonal/titles_en.json', 'assets/seasonal/events.json'})
    require({key for key in staged if key.startswith('assets/seasonal/')} == seasonal,
            'Unexpected seasonal assets: expected the calendar, campaign, translations and 112 mobile WebP files')
    if not args.godot:
        (stage / WORLD_DIR / 'index.html').write_bytes(world_document(merged / 'flutter_assets' / WORLD_DIR))
    for entry in merged.iterdir():
        if entry.name in ('flutter_assets', 'dolby'):
            continue
        for source in entry.rglob('*') if entry.is_dir() else [entry]:
            path = source.relative_to(merged)
            if source.is_file() and not excluded(Path('assets') / path):
                require(source.resolve() == source, 'Linked Android asset')
                target = args.assets_out / path
                target.parent.mkdir(parents=True, exist_ok=True)
                shutil.copyfile(source, target)


def pack(args, work):
    for output in (args.assets_out, args.jni_out):
        require(not output.exists() or not any(output.iterdir()), f'Expected an empty output directory: {output}')
    origin = setting('KUMA_ORIGIN')
    private = setting('KUMA_PRIVATE_KEY')
    del os.environ['KUMA_PRIVATE_KEY']
    require(private.is_file() and private.stat().st_size == 64 and not private.stat().st_mode & 0o077 and
            not any(private.is_relative_to(root) for root in (ROOT, origin, args.engine.parents[3])),
            'KUMA_PRIVATE_KEY must be a private 64-byte file outside source checkouts (chmod 600)')
    # Use immutable Git objects, never a modified worktree script with access to the key.
    for name in ('asset_packer/flutter_asset_packer.dart', 'asset_packer/packer_format.dart',
                 'linker/payload_section.S', 'linker/libpayload.ver'):
        data = run('git', '-C', origin, 'show', f"{PINS['KUMA_SHA']}:custom-engine/{name}", stdout=subprocess.PIPE)
        (work / Path(name).name).write_bytes(data)
    stage = work / 'flutter_assets'
    stage_assets(args, stage)
    run(args.dart, work / 'flutter_asset_packer.dart', '--input', stage, '--output', work,
        '--compression', 'auto', '--hash', 'fnv1a', '--alignment', '16', cwd=work)
    signed = work / 'signed.bin'
    run(args.signer, 'sign', '--input', work / 'payload.bin', '--output', signed,
        '--private', private, '--alignment', '16')
    run(args.signer, 'verify', '--input', signed, '--public', args.public)
    native = work / 'libpayload.so'
    run(args.llvm / 'clang', '--target=' + TARGETS[args.abi][0], '-shared', '-nostdlib',
        '-DPAYLOAD_FILE="signed.bin"', 'payload_section.S', '-Wl,-soname,libpayload.so',
        '-Wl,--version-script=libpayload.ver,--gc-sections,--strip-all,--rosegment',
        '-Wl,-z,max-page-size=16384,-z,common-page-size=16384', '-o', native, cwd=work)
    target = args.jni_out / args.abi / native.name
    target.parent.mkdir(parents=True, exist_ok=True)
    native.replace(target)


def readelf(args, lib, *flags):
    return run(args.llvm / 'llvm-readelf', '--wide', *flags, lib, stdout=subprocess.PIPE, text=True)


def section(table):
    matches = re.findall(r'\]\s+\.flutter_payload\s+PROGBITS\s+(\w+)\s+(\w+)\s+(\w+)\s+\w+\s+A\s', table)
    require(len(matches) == 1 and len(re.findall(r'\]\s+\.flutter_payload\s', table)) == 1,
            'Expected one read-only allocatable .flutter_payload section')
    return tuple(int(field, 16) for field in matches[0])


def verify_payload(args, lib, table, data):
    address, offset, size = section(table)
    loads = re.findall(r'^\s*LOAD\s+(0x\w+)\s+(0x\w+)\s+0x\w+\s+(0x\w+)\s+0x\w+\s+R\s+(0x\w+)',
                       table, re.M)
    require(any(int(start, 16) <= offset and offset + size <= int(start, 16) + int(length, 16) and
                int(base, 16) - int(start, 16) == address - offset and int(align, 16) >= 16384
                for start, base, length, align in loads), 'Payload is not in a 16 KiB-aligned read-only LOAD')
    symbols = readelf(args, lib, '--dyn-syms')
    for name, value in [('start', address), ('end', address + size)]:
        match = re.search(rf'\d+:\s+(\w+)\s+\d+\s+\w+\s+GLOBAL\s+DEFAULT\s+\d+\s+__flutter_payload_{name}\b', symbols)
        require(match and int(match[1], 16) == value, f'Bad __flutter_payload_{name}')
    require(data[offset:offset + 8] == b'FEAP\x03\x00\x04\x00', 'Expected signed FEAP v3')
    signed = lib.with_suffix('.bin')
    require(offset + size <= len(data), 'Truncated .flutter_payload section')
    payload = memoryview(data)[offset:offset + size]
    if args.expected_lib:
        _, start, length = section(readelf(args, args.expected_lib, '--sections'))
        with args.expected_lib.open('rb') as file, mmap.mmap(file.fileno(), 0, access=mmap.ACCESS_READ) as expected:
            require(length == size and payload == memoryview(expected)[start:start + size],
                    'APK payload differs from the current signed build')
    signed.write_bytes(payload)
    run(args.signer, 'verify', '--input', signed, '--public', args.public)
    print(f'FEAP v3: {size} bytes, sha256={sha(signed)}')


def verify(args, work):
    os.environ.pop('KUMA_PRIVATE_KEY', None)
    signature = run(args.build_tools / 'apksigner', 'verify', '--verbose', '--print-certs', args.apk,
                    text=True, stdout=subprocess.PIPE)
    require('Verified using v2 scheme (APK Signature Scheme v2): true' in signature and
            'CN=Android Debug' not in signature, 'Expected a release APK signature (v2)')
    run(args.build_tools / 'zipalign', '-c', '-P', '16', '4', args.apk)
    with ZipFile(args.apk) as apk:
        names = apk.namelist()
        require(len(names) == len(set(names)), 'Duplicate APK entries')
        required = {'AndroidManifest.xml', 'classes.dex', 'resources.arsc'}
        for artifact in ('assets/nova_world.pck', f'lib/{args.abi}/libgodot_android.so'):
            require((artifact in names) == args.godot, f'Wrong engine artifact: {artifact}')
        required.update(f'lib/{args.abi}/lib{name}.so' for name in ('flutter', 'app', 'payload'))
        require(required <= set(names), f'Missing release files: {required.difference(names)}')
        require(not any('flutter_assets' in PurePosixPath(name).parts for name in names),
                'Unexpected unpacked Flutter assets')
        for name in names:
            path = PurePosixPath(name)
            require(not path.is_absolute() and '..' not in path.parts and '\\' not in name and
                    str(path) == name.rstrip('/') and not excluded(path) and not name.startswith('assets/dolby/'),
                    f'Unexpected APK entry: {name}')
            if not name.startswith('lib/') or name.endswith('/'):
                continue
            require(len(path.parts) == 3 and path.parts[1] == args.abi and path.suffix == '.so' and
                    apk.getinfo(name).compress_type in (ZIP_DEFLATED, ZIP_STORED), f'Unexpected native entry: {name}')
            lib = work / path.name
            data = apk.read(name)
            _, width, machine = TARGETS[args.abi]
            require(data[:6] == b'\x7fELF' + bytes([width, 1]) and struct.unpack_from('<HH', data, 16) == (3, machine),
                    f'Wrong ELF architecture or type: {name}')
            lib.write_bytes(data)
            table = readelf(args, lib, '--sections', '--program-headers')
            require('.debug_info' not in table and '.symtab' not in table, f'Unstripped library: {name}')
            if path.name in ('libpayload.so', 'libflutter.so'):
                require(not ASSET_LITERAL.search(data), f'Plaintext asset path in {name}')
            if path.name == 'libpayload.so':
                verify_payload(args, lib, table, data)
            else:
                require('.flutter_payload' not in table, f'Second payload in {name}')
            if path.name == 'libflutter.so':
                require(identity(data, args.info['marker']) == args.info['binary'], 'APK local engine mismatch')
            del data
            lib.unlink()
    print(f'Verified packed Nova release: {args.abi}, {args.apk}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest='command', required=True)
    build = commands.add_parser('pack')
    check = commands.add_parser('verify')
    for cmd in (build, check):
        cmd.add_argument('--ndk', type=Path, required=True)
        cmd.add_argument('--godot', action='store_true')
    for name in ('dart', 'assets', 'depfile', 'assets-out', 'jni-out'):
        build.add_argument('--' + name, type=Path, required=True)
    check.add_argument('--apk', type=Path, required=True)
    check.add_argument('--build-tools', type=Path, required=True)
    check.add_argument('--expected-lib', type=Path)
    args = parser.parse_args()
    args.abi = os.environ.get('KUMA_PACKED_ABI')
    require(args.abi in TARGETS, 'Set KUMA_PACKED_ABI to one supported Android ABI')
    args.signer = setting('KUMA_SIGNER')
    args.public = setting('KUMA_PUBLIC_KEY')
    args.engine = setting('KUMA_ENGINE_OUT')
    args.info = json.loads((args.engine / '.kuma-build').read_text())
    require(args.engine.name.endswith('_packed') and args.info['mode'] == 'release' and
            ABIS.get(args.info['platform']) == args.abi and args.public.stat().st_size == 32 and
            args.info.get('public_key') == sha(args.public) and
            args.info['marker'] == f"KumaEngine/{PINS['KUMA_SHA'][:9]}/{PINS['FLUTTER_TAG']}",
            'Not a matching signed-only Kuma release build')
    host = {'darwin': 'darwin-x86_64', 'linux': 'linux-x86_64'}[sys.platform]
    args.llvm = args.ndk.resolve() / 'toolchains/llvm/prebuilt' / host / 'bin'
    directory = None
    if args.command == 'pack':
        directory = args.jni_out.parent
        directory.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='kuma-release-', dir=directory) as temp:
        if args.command == 'pack':
            pack(args, Path(temp).resolve())
        else:
            verify(args, Path(temp))


if __name__ == '__main__':
    try:
        main()
    except (OSError, BadZipFile, ValueError, KeyError, struct.error) as error:
        raise SystemExit(f'Kuma release failed: {error}') from None
