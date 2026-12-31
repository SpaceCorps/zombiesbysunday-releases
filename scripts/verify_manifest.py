import hashlib
import json
import re
import sys
from pathlib import Path

ALLOWED = {'zombiesbysunday-windows-x64.exe', 'zombiesbysunday-windows-x64.msi'}
TAG = re.compile(r'v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)', re.ASCII)
SHA256 = re.compile(r'[a-f0-9]{64}', re.ASCII)
CHECKS = frozenset({'windows_sdk','native_tests','authenticode_signature','publisher_pin','standalone_install','standalone_launch','private_entitlement_delivery','refund_revocation'})

def require(condition):
    if not condition:
        raise ValueError('candidate rejected')

def unique_pairs(items):
    result = {}
    for key, value in items:
        require(key not in result)
        result[key] = value
    return result

def digest(path):
    with path.open('rb') as f:
        return hashlib.file_digest(f, 'sha256').hexdigest()

def validate(directory, tag, approved_hash, metadata_only=False):
    require(TAG.fullmatch(tag) is not None and len(tag) <= 64)
    require(SHA256.fullmatch(approved_hash) is not None)
    root = Path(directory)
    path = root / 'release-manifest.json'
    require(path.is_file() and not path.is_symlink() and path.stat().st_size <= 8192)
    require(digest(path) == approved_hash)
    m = json.loads(path.read_text(encoding='utf-8'), object_pairs_hook=unique_pairs)
    require(type(m) is dict and set(m) == {'schema_version','version','provenance_sha256','installer','checks'})
    require(type(m['schema_version']) is int and m['schema_version']==2)
    require(m['version']==tag[1:])
    require(type(m['provenance_sha256']) is str and SHA256.fullmatch(m['provenance_sha256']))
    i=m['installer']
    require(type(i) is dict and set(i)=={'filename','sha256','bytes'})
    require(type(i['filename']) is str and i['filename'] in ALLOWED)
    require(type(i['sha256']) is str and SHA256.fullmatch(i['sha256']))
    require(type(i['bytes']) is int and 0 < i['bytes'] <= 5 * 1024**3)
    c=m['checks']
    require(type(c) is dict and set(c)==CHECKS and all(v is True for v in c.values()))
    if metadata_only:
        require({p.name for p in root.iterdir()}=={'release-manifest.json'})
        return i['filename']
    require({p.name for p in root.iterdir()}=={'release-manifest.json',i['filename']})
    p=root/i['filename']
    require(p.is_file() and not p.is_symlink() and p.stat().st_size==i['bytes'] and digest(p)==i['sha256'])
    return i['filename']

if __name__=='__main__':
    try:
        if len(sys.argv) not in (4,5) or (len(sys.argv)==5 and sys.argv[4]!='--metadata-only'):
            raise ValueError('arguments')
        print(validate(*sys.argv[1:4], metadata_only=len(sys.argv)==5))
    except (ValueError,TypeError,KeyError,OSError):
        print('Candidate rejected by manifest/asset policy',file=sys.stderr)
        sys.exit(1)
