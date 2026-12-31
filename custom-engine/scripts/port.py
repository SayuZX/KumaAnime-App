#!/usr/bin/env python3
"""Reconstruct the overlay from immutable Kuma + Flutter Git objects."""
import argparse
import hashlib
import os
from pathlib import Path
import subprocess
import tempfile

ENGINE = Path(__file__).resolve().parents[1]
ASSETS = Path('engine/src/flutter/assets')
SOURCES = '''asset_encryptor.cc asset_hash.cc asset_hash.h asset_hash_unittests.cc
asset_signer.cc packed_asset_cache.cc packed_asset_cache.h packed_asset_cache_unittests.cc
packed_asset_crypto.cc packed_asset_crypto.h packed_asset_resolver.cc packed_asset_resolver.h
packed_asset_resolver_filecheck.cc packed_asset_resolver_unittests.cc packed_asset_signature.cc
packed_asset_signature.h packed_payload_section.S packed_payload_section_test.cc
 testdata/packed_payload_fixture.bin'''.split()


def blob(root, path):
    return subprocess.check_output(['git', '-C', root, 'show', f'HEAD:{path}'])


def prepare(sdk, origin, stage):
    port = Path('custom-engine/engine_patch/flutter-3.47.5')
    integration = blob(origin, port / 'integration.patch')
    # Flutter 3.50 stages ASSETS and JNI through AGP transforms in Nova instead.
    native = integration.split(b'diff --git a/packages/flutter_tools/', 1)[0]
    patches = [native, *(p.read_bytes() for p in sorted((ENGINE / 'patches').glob('*.patch')))]
    originals = {}
    for patch in patches:
        for line in patch.splitlines():
            if line.startswith(b'--- a/'):
                path = Path(line[6:].decode())
                if not path.is_relative_to('engine/src/flutter') or '..' in path.parts:
                    raise SystemExit(f'Unexpected patch path: {path}')
                if path not in originals:
                    originals[path] = blob(sdk, path)
                    (stage / path).parent.mkdir(parents=True, exist_ok=True)
                    (stage / path).write_bytes(originals[path])
        subprocess.run(['git', 'apply', '--recount', '--whitespace=error', '-'],
                       cwd=stage, input=patch, check=True)
    for name in SOURCES:
        source = port / name if name == 'packed_asset_signature.cc' else Path('assets') / name
        path = ASSETS / name
        originals[path] = None
        (stage / path).parent.mkdir(parents=True, exist_ok=True)
        (stage / path).write_bytes(blob(origin, source))
    return originals


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('sdk', type=Path)
    parser.add_argument('origin', type=Path)
    parser.add_argument('--check', action='store_true')
    args = parser.parse_args()
    digest = hashlib.sha256((ENGINE / 'configs/revisions.env').read_bytes())
    with tempfile.TemporaryDirectory(prefix='kuma-port-') as temp:
        # Isolate git apply from parent repositories, even if TMPDIR is in a checkout.
        subprocess.run(['git', 'init', '-q', temp], check=True)
        stage = Path(temp)
        originals = prepare(args.sdk, args.origin, stage)
        updates = []
        for path, original in originals.items():
            target = args.sdk / path
            if target.resolve() != args.sdk.resolve() / path:
                raise SystemExit(f'Refusing symlink: {target}')
            current = target.read_bytes() if target.exists() else None
            desired = (stage / path).read_bytes()
            digest.update(str(path).encode() + b'\0' + hashlib.sha256(desired).digest())
            if current == desired:
                continue
            if args.check or current != original:
                raise SystemExit(f'Overlay mismatch at {target}; use a fresh KUMA_WORKSPACE')
            updates.append((target, desired))
        for target, desired in updates:
            target.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as output:
                output.write(desired)
            os.replace(output.name, target)
    print(digest.hexdigest())


if __name__ == '__main__':
    main()
