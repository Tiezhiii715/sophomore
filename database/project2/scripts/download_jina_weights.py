"""Download only the pinned official safetensors, in verified HTTP ranges."""
from concurrent.futures import ThreadPoolExecutor, as_completed
import hashlib
import json
from pathlib import Path
import time
import urllib.request

from huggingface_hub import HfApi

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'data/jina_vectors_20261205'
META = json.loads((OUT / 'model_repository.json').read_text(encoding='utf-8'))
INFO = HfApi().model_info(META['model'], revision=META['revision'], files_metadata=True)
FILE = next(s for s in INFO.siblings if s.rfilename == 'model.safetensors')
EXPECTED = FILE.lfs.sha256
SIZE = FILE.size
PARTS = OUT / 'download_parts'
PARTS.mkdir(exist_ok=True)
CHUNK = 8 * 1024 * 1024
URL = f"https://huggingface.co/{META['model']}/resolve/{META['revision']}/model.safetensors"


def fetch(offset):
    end = min(offset + CHUNK, SIZE) - 1
    path = PARTS / f'{offset:09d}.part'
    if path.exists() and path.stat().st_size == end - offset + 1:
        return path
    for attempt in range(4):
        try:
            request = urllib.request.Request(URL + f'?download=true&range_start={offset}',
                headers={'Range': f'bytes={offset}-{end}', 'User-Agent': 'project2-local-embedding'})
            with urllib.request.urlopen(request, timeout=45) as response:
                expected_range = f'bytes {offset}-{end}/{SIZE}'
                if response.status != 206 or response.headers.get('Content-Range') != expected_range:
                    raise RuntimeError('Server did not return the requested byte range')
                data = response.read(end - offset + 2)
            if len(data) != end - offset + 1:
                raise RuntimeError('Incomplete HTTP range')
            path.write_bytes(data)
            return path
        except Exception:
            if attempt == 3:
                raise
            time.sleep(1 + attempt)


def main():
    offsets = list(range(0, SIZE, CHUNK))
    start = time.monotonic()
    completed = 0
    with ThreadPoolExecutor(max_workers=4) as pool:
        for future in as_completed([pool.submit(fetch, offset) for offset in offsets]):
            path = future.result()
            completed += path.stat().st_size
            print(json.dumps({'downloaded_mb': round(completed / 1_000_000, 1),
                'total_mb': round(SIZE / 1_000_000, 1), 'elapsed_seconds': round(time.monotonic() - start, 1)}), flush=True)
    model_path = ROOT / 'model_cache/hub/models--jinaai--jina-embeddings-v5-text-nano-text-matching/snapshots' / META['revision']
    temporary = model_path / 'model.safetensors.download'
    h = hashlib.sha256()
    with temporary.open('wb') as output:
        for offset in offsets:
            data = (PARTS / f'{offset:09d}.part').read_bytes()
            h.update(data)
            output.write(data)
    assert temporary.stat().st_size == SIZE and h.hexdigest() == EXPECTED
    target = model_path / 'model.safetensors'
    if target.exists():
        assert hashlib.sha256(target.read_bytes()).hexdigest() == EXPECTED
    else:
        temporary.rename(target)
    (OUT / 'download_verification.json').write_text(json.dumps({'sha256': EXPECTED,
        'size': SIZE, 'revision': META['revision'], 'verified': True}, indent=2) + '\n', encoding='utf-8')
    print('Official weights verified and ready.', flush=True)


if __name__ == '__main__':
    main()
