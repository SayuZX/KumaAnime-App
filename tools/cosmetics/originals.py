"""Import split Nova archives without recompressing any animation (requires Pillow).

python originals.py /path/to/volumes --previous output/cosmetics --recover-from Nova-Profile-V3.1-Flutter.zip
Only --recover-from permits network reads, limited to the exact missing original catalog URLs.
"""
import argparse
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
import io
import json
from pathlib import Path
import re
import struct
import subprocess
from zipfile import ZipFile
import zlib

from PIL import Image

from catalog_core import ROOT, AVATARS, check, digest, load_json, atomic_write, unique, read_bytes, identity

MAX_ANIMATION = 24 << 20
MAX_PREVIEW = 512 << 10
VERSION = '4'
LIMIT = 4 << 20


def encode(value):
    return json.dumps(value, separators=(',', ':'), ensure_ascii=False).encode()


def index_archives(directory):
    archives, index = {}, {}
    for path in sorted(directory.glob('*.zip')):
        check(not path.is_symlink() and not re.search(r'lite', path.name, re.I), f'Unexpected archive {path.name}')
        with ZipFile(path) as archive:
            archives[path.name] = {'sha256': digest(path.read_bytes()), 'members': len(archive.infolist())}
            for info in archive.infolist():
                if info.is_dir():
                    continue
                name = info.filename
                check(not name.startswith('/') and '..' not in name.split('/') and '\\' not in name and
                      name not in index and 0 < info.file_size <= MAX_ANIMATION, f'Invalid member: {name}')
                index[name] = path
    return archives, index


def member(index, name):
    with ZipFile(index[name]) as archive:
        return archive.read(name)


def catalogs(index):
    avatars, effects, media = {}, {}, {}
    for name in sorted(index):
        if not name.endswith('/Katalog.json'):
            continue
        parent = name.split('/')[0]
        avatar = parent.startswith('Avatar-')
        check(avatar or parent.startswith('Efek-'), f'Unknown volume {parent}')
        rows = json.loads(member(index, name), object_pairs_hook=unique)
        if not avatar:
            assets = json.loads(member(index, f'{parent}/Aset.json'), object_pairs_hook=unique)
            for key, spec in assets.items():
                check(key not in media, f'Duplicate {key}')
                media[key] = (f'{parent}/{key}', spec)
        for row in rows:
            target = avatars if avatar else effects
            key = row['asset']
            check(key not in target, f'Duplicate source ID {key}')
            target[key] = row
            if avatar:
                check(re.fullmatch(r'a_[0-9a-f]{32}\.png', key), f'Bad avatar ID {key}')
                media[row['file']] = (f"{parent}/{row['file']}", row)
    check({name for name in index if name.endswith('.png')} == {name for name, _ in media.values()},
          'ZIP members do not match catalog inventory')
    return avatars, effects, media


def recover(effects, media, archive, cache):
    with ZipFile(archive) as source:
        rows = json.loads(source.read('nova_profile_frame/assets/catalog.json'), object_pairs_hook=unique)
    old = [row for row in rows if row['type'] == 'effect']
    check(len(old) == 383 and sum(len(row['layers']) for row in old) == 827, 'Wrong recovery catalog')
    missing = {}
    for i, row in enumerate(old, 1):
        key = row['id']
        check(re.fullmatch(r'[0-9]{16,21}', key), 'Invalid effect asset ID')
        layers = []
        urls = {}
        for number, layer in enumerate(row['layers']):
            file = f'{key}_l{number}.png'
            check(layer['path'] == f'assets/collectibles/profile_effects/{file}', 'Invalid layer source')
            urls[f'effects/{file}'] = layer['path']
            layers.append(dict(file=f'effects/{file}', start=layer['start'], duration=layer['duration'],
                               loop=layer['loop'], loopDelay=layer['delay'], zIndex=layer['z']))
        existing = effects.get(key)
        if existing:
            check([{k: v[k] for k in layers[0]} for v in existing['layers']] == layers,
                  f'{key}: source metadata mismatch')
            continue
        thumb = f'{key}_thumb.png'
        check(row['preview'] == f'assets/collectibles/profile_effects/{thumb}', 'Invalid preview source')
        urls[f'thumbs/{thumb}'] = row['preview']
        missing.update(urls)
        effects[key] = dict(asset=key, displayName=row['title'], collection=row['collection'],
                            thumbnail=f'thumbs/{thumb}', layers=layers, index=i)

    def fetch(entry):
        name, path = entry
        url = 'https://elwey.fr/' + path
        dest = cache / name
        receipt = dest.with_suffix('.json')
        if receipt.is_file():
            spec = load_json(receipt)
            check(spec['source'] == url, f'Source changed: {name}')
        else:
            data = subprocess.check_output(['curl', '--fail', '--silent', '--show-error', '--proto', '=https',
                                            '--max-time', '90', '--max-filesize', str(MAX_ANIMATION), url])
            check(data.startswith(b'\x89PNG\r\n\x1a\n') and data[-8:-4] == b'IEND', f'Not original PNG: {name}')
            spec = dict(source=url, bytes=len(data), sha256=digest(data))
            atomic_write(dest, data)
            atomic_write(receipt, encode(spec))
        return name, (dest, spec)

    print(f'Recovering {len(missing)} absent source files using original URLs; no WebP motion', flush=True)
    with ThreadPoolExecutor(max_workers=4) as pool:
        media.update(pool.map(fetch, missing.items()))


def inspect_png(data, spec, animated):
    check(data.startswith(b'\x89PNG\r\n\x1a\n'), 'Invalid PNG')
    width, height = struct.unpack_from('>II', data, 16)
    check(0 < width <= 4096 and 0 < height <= 4096 and width * height <= 8 << 20, 'Unsafe canvas')
    count, frames, loops, duration, sequence = 0, 0, 1, 0, 0
    kind = None
    offset = 8
    while offset + 12 <= len(data):
        size, kind = struct.unpack_from('>I4s', data, offset)
        end = offset + 8 + size
        check(end + 4 <= len(data) and zlib.crc32(memoryview(data)[offset + 4:end]) ==
              struct.unpack_from('>I', data, end)[0], 'PNG chunk CRC mismatch')
        if kind == b'acTL':
            count, loops = struct.unpack_from('>II', data, offset + 8)
            check(animated and count > 1 and count <= 4096, 'Invalid animation count')
        elif kind in (b'fcTL', b'fdAT'):
            check(struct.unpack_from('>I', data, offset + 8)[0] == sequence, 'Invalid APNG sequence')
            sequence += 1
            if kind == b'fcTL':
                w, h, x, y, num, den, disposal, blend = struct.unpack_from('>IIIIHHBB', data, offset + 12)
                check(0 < w <= width - x and 0 < h <= height - y and disposal <= 2 and blend <= 1,
                      'Invalid APNG control')
                duration += num / (den or 100)
                frames += 1
        offset = end + 4
        if kind == b'IEND':
            break
    check(offset == len(data) and kind == b'IEND', 'Truncated PNG')
    if animated:
        check(frames > 1 and frames == count and duration > 0, 'Invalid APNG timeline')
    details = dict(width=width, height=height, frames=frames or 1, loops=loops)
    for field, value in details.items():
        check(spec.get(field, value) == value, f'Incorrect {field}')
    return {**details, 'durationUs': round(duration * 1000000)}


def thumbnail(data):
    # Only the catalog thumbnail is derived. Keep alpha and never rewrite the APNG.
    with Image.open(io.BytesIO(data)) as src:
        if src.info.get('default_image'):
            src.seek(1)
        image = src.convert('RGBA')
        if not image.getbbox() and src.is_animated:
            for i in range(src.tell() + 1, src.n_frames):
                src.seek(i)
                image = src.convert('RGBA')
                if image.getbbox():
                    break
        image.thumbnail((256, 320), Image.Resampling.LANCZOS)
        out = io.BytesIO()
        image.save(out, 'WEBP', lossless=True, method=2)
        return out.getvalue()


def store(root, folder, data, extension):
    sha = digest(data)
    name = f'{folder}/{sha}.{extension}'
    dest = root / name
    if not dest.exists() or digest(read_bytes(dest, MAX_ANIMATION)) != sha:
        atomic_write(dest, data)
    return dict(path=name, sha256=sha, bytes=len(data))


def import_originals(args):
    out = args.out
    archives, index = index_archives(args.directory)
    avatars, effects, media = catalogs(index)
    print(f'{len(archives)} ZIPs: {len(avatars)} avatars, {len(effects)} effects, '
          f'{sum(len(row["layers"]) for row in effects.values())} layers', flush=True)
    if args.recover_from:
        recover(effects, media, args.recover_from, out / 'recovered')
    legacy = {a['url'].split('/')[-1].split('?')[0]: a['id'] for a in load_json(AVATARS / 'manifest.json')['items']}
    check(set(legacy) <= avatars.keys(), 'Missing legacy avatar identity')
    previous = load_json(args.previous / 'manifests/catalog-v3.1.json')['items']
    check({r['id'] for r in previous if r['slot'] == 'effect'} <= {f'effect_{key}' for key in effects},
          'Missing original effects; provide all volumes or --recover-from')
    inventory = {}
    def process(entry):
        key, (source, spec) = entry
        data = read_bytes(source, MAX_ANIMATION) if isinstance(source, Path) else member(index, source)
        check(len(data) == spec['bytes'] and digest(data) == spec['sha256'], f'Source checksum mismatch: {key}')
        still = key.startswith('thumbs/')
        avatar = key.startswith('Dekorasi/')
        details = inspect_png(data, spec, not still)
        folder = 'avatar-decorations' if avatar else 'profile-effects'
        ref = store(out, folder, data, 'png') if not still else None
        preview = store(out, 'thumbnails', thumbnail(data), 'webp') if avatar or still else None
        check(not preview or preview['bytes'] <= MAX_PREVIEW, f'Thumbnail too large: {key}')
        return key, (ref, preview, dict(**details, sha256=spec['sha256'], bytes=len(data),
                                      source=spec.get('source', spec.get('src')),
                                      archive=index[source].name if isinstance(source, str) else None))
    with ThreadPoolExecutor(max_workers=5) as pool:
        inventory.update(pool.map(process, media.items()))
    items = []
    for row in sorted(avatars.values(), key=lambda r: r['index']):
        asset = row['asset']
        key = legacy.get(asset, 'avatar_' + asset[2:-4])
        motion, preview, _ = inventory[row['file']]
        items.append(dict(id=key, slot='avatar', title=row['name'], collection=row['collection'],
                          thumbnail=preview, motion=motion))
    for row in sorted(effects.values(), key=lambda r: r['index']):
        layers = []
        for layer in row['layers']:
            timing = {k: layer[k] for k in ('start', 'duration', 'loop', 'loopDelay', 'zIndex')}
            check(type(timing['loop']) is bool and all(type(v) is int and 0 <= v <= 3600000
                  for k, v in timing.items() if k != 'loop') and timing['duration'], 'Invalid layer timing')
            layers.append({**timing, 'motion': inventory[layer['file']][0]})
        check(1 <= len(layers) <= 8, 'Invalid layer count')
        items.append(dict(id='effect_' + row['asset'], slot='effect', title=row['displayName'].strip(),
                          collection=row['collection'].strip(), thumbnail=inventory[row['thumbnail']][1], layers=layers))
    for plate in previous:
        if plate['slot'] != 'nameplate':
            continue
        for kind in ('thumbnail', 'motion'):
            ref = plate[kind]
            data = read_bytes(args.previous / ref['path'], MAX_ANIMATION)
            check(ref == store(out, 'nameplates' if kind == 'motion' else 'thumbnails', data, 'webp'),
                  'Invalid original nameplate')
        items.append(plate)
    for row in items:
        identity(row, set(legacy.values()))
    check(set(inventory) == ({a['file'] for a in avatars.values()} |
                             {e['thumbnail'] for e in effects.values()} |
                             {l['file'] for e in effects.values() for l in e['layers']}),
          'Unreferenced PNGs in the supplied catalog')
    check(len({r['id'] for r in items}) == len(items) <= 2500, 'Duplicate or excessive item count')
    counts = Counter(r['slot'] for r in items)
    counts['layers'] = sum(len(r.get('layers', [])) for r in items)
    check(counts['avatar'] >= 726 and counts['effect'] >= 383 and counts['layers'] >= 827 and
          counts['nameplate'] >= 321, 'Incomplete original collection')
    manifest = encode({'version': VERSION, 'items': items})
    check(len(manifest) <= LIMIT, 'Oversized catalog')
    pin = digest(manifest)
    atomic_write(out / f'manifests/{pin}.json', manifest)
    atomic_write(out / 'inventory.json', encode(dict(archives=archives, counts=counts, legacy=legacy,
                 catalogSha256=pin, files={k: v[2] for k, v in inventory.items()})))
    print(f'{dict(counts)}, {len(manifest)} bytes, sha256={pin}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--out', type=Path, default=ROOT / 'output/cosmetics/originals')
    parser.add_argument('--previous', type=Path, default=ROOT / 'output/cosmetics')
    parser.add_argument('--recover-from', type=Path)
    import_originals(parser.parse_args())
