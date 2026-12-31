"""Identity and content checks shared by the original and legacy catalog importers."""
import hashlib
import json
from pathlib import Path
import re
import tempfile

ROOT = Path(__file__).resolve().parents[2]
AVATARS = ROOT / 'assets/decorations'
FOLDERS = {'avatar': 'avatar-decorations', 'effect': 'profile-effects', 'nameplate': 'nameplates'}
RETIRED_EFFECTS = {'effect_kyoto', 'effect_stardust', 'effect_neon', 'effect_sakura', 'effect_tide'}
RETIRED_COLLECTIONS = {'avatar': {'nature', 'seasonal'}, 'effect': {'seasonal', 'nova', 'nova originals'}}
CATALOG_LIMIT = 2 << 20


def check(ok, message):
    if not ok:
        raise ValueError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def unique(pairs):
    result = {}
    for key, value in pairs:
        check(key not in result, f'Duplicate JSON key: {key}')
        result[key] = value
    return result


def read_bytes(path, limit):
    check(not path.is_symlink() and path.is_file() and 0 < path.stat().st_size <= limit,
          f'Missing, empty, linked or oversized file: {path}')
    return path.read_bytes()


def load_json(path):
    return json.loads(read_bytes(path, CATALOG_LIMIT), object_pairs_hook=unique)


def atomic_write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    stream = tempfile.NamedTemporaryFile(dir=path.parent, delete=False)
    temp = Path(stream.name)
    try:
        with stream:
            stream.write(data)
        temp.chmod(0o644)
        temp.replace(path)
    finally:
        temp.unlink(missing_ok=True)


def identity(row, legacy):
    key, slot = row['id'], row['slot']
    check(slot in FOLDERS and re.fullmatch(r'[a-z0-9][a-z0-9_-]{0,62}', key) and key not in RETIRED_EFFECTS,
          f'Invalid or reserved {slot} ID: {key}')
    if slot != 'avatar' or key not in legacy:
        check(re.fullmatch(slot + r'_[a-z0-9][a-z0-9_-]*', key), f'Expected {slot}_ prefix: {key}')
    for field in ('title', 'collection'):
        text = row[field]
        check(isinstance(text, str) and text and text == text.strip() and len(text.encode('utf-16-le')) <= 200,
              f'{key}: invalid {field}')
    check(row['collection'].casefold() not in RETIRED_COLLECTIONS.get(slot, ()), f'{key}: retired collection')
    return {field: row[field] for field in ('id', 'slot', 'title', 'collection')}
