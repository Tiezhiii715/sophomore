"""Encode movie synopses offline; retain the existing MiniLM vectors unchanged."""
import csv
import hashlib
import importlib.metadata
import json
import os
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'data/jina_vectors_20261205'
CACHE = ROOT / 'model_cache'
os.environ['HF_HOME'] = str(CACHE)
os.environ['HF_HUB_CACHE'] = str(CACHE / 'hub')
os.environ['HF_MODULES_CACHE'] = str(CACHE / 'modules')
os.environ['HF_HUB_OFFLINE'] = '1'
os.environ['TRANSFORMERS_OFFLINE'] = '1'
os.environ['TOKENIZERS_PARALLELISM'] = 'false'
os.environ['HF_HUB_DISABLE_SYMLINKS_WARNING'] = '1'

import numpy as np
import torch
from sentence_transformers import SentenceTransformer


def digest(path):
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def write_json(path, value):
    temporary = path.with_suffix('.tmp')
    temporary.write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    temporary.replace(path)


def main():
    started = time.monotonic()
    csv.field_size_limit(100_000_000)
    snapshot_path = OUT / 'source_snapshot.csv'
    with snapshot_path.open(encoding='utf-8', newline='') as stream:
        snapshot = json.loads(next(csv.DictReader(stream))['snapshot'])
    movies = snapshot['movies']
    assert snapshot['database'] == 'project2' and len(movies) == 9951
    assert snapshot['old_feature_rows'] == 9951
    assert len({m['movieid'] for m in movies}) == len(movies)
    assert all(m['description'] and m['description'].strip() for m in movies)
    assert [m['movieid'] for m in movies] == sorted(m['movieid'] for m in movies)
    texts = [m['description'] for m in movies]
    repository = json.loads((OUT / 'model_repository.json').read_text(encoding='utf-8'))
    model_path = CACHE / 'hub/models--jinaai--jina-embeddings-v5-text-nano-text-matching/snapshots' / repository['revision']
    assert (model_path / 'model.safetensors').stat().st_size == 423543712
    input_hash = hashlib.sha256(json.dumps([(m['movieid'], m['description']) for m in movies], ensure_ascii=False).encode()).hexdigest()
    preserved = {
        'old_vectors': ROOT / 'data/similarity_trial_20261204/synopsis_vectors.npy',
        'old_manifest': ROOT / 'data/similarity_trial_20261204/manifest.json',
        'report': ROOT / 'report.md',
    }
    preserved_hashes = {name: digest(path) for name, path in preserved.items()}
    run_identity = {'model': repository['model'], 'revision': repository['revision'],
                    'input_hash': input_hash, 'dimensions': 768, 'dtype': 'float32',
                    'prompt': 'Document: ', 'normalization': 'L2', 'pooling': 'last-token'}
    identity_path = OUT / 'run_identity.json'
    if identity_path.exists():
        assert json.loads(identity_path.read_text(encoding='utf-8')) == run_identity
    else:
        write_json(identity_path, run_identity)
    torch.set_num_threads(8)
    torch.set_num_interop_threads(1)
    print('Loading pinned model locally on CPU in float32.', flush=True)
    model = SentenceTransformer(str(model_path), device='cpu', local_files_only=True,
        trust_remote_code=True, model_kwargs={'dtype': torch.float32, 'attn_implementation': 'sdpa', 'use_safetensors': True})
    assert model.get_embedding_dimension() == 768
    assert model.prompts['document'] == 'Document: '
    assert model.default_prompt_name == 'document'
    assert model[1].pooling_mode == 'lasttoken'
    lengths = [len(x) for x in model.tokenizer(['Document: ' + text for text in texts],
                add_special_tokens=True, truncation=False)['input_ids']]
    truncated = sum(n > model.max_seq_length for n in lengths)
    assert truncated == 0, 'Inspect overlength descriptions before encoding.'
    print(json.dumps({'movies': len(movies), 'dimensions': 768, 'max_sequence_length': model.max_seq_length,
        'longest_input_tokens': max(lengths), 'truncated_synopses': truncated}), flush=True)
    sample = texts[:3]
    smoke_start = time.monotonic()
    smoke_batch = model.encode(sample, batch_size=3, prompt_name='document',
        normalize_embeddings=True, show_progress_bar=False, convert_to_numpy=True)
    smoke_single = model.encode(sample, batch_size=1, prompt_name='document',
        normalize_embeddings=True, show_progress_bar=False, convert_to_numpy=True)
    padding_error = float(np.max(np.abs(smoke_batch - smoke_single)))
    assert smoke_batch.shape == (3, 768) and np.isfinite(smoke_batch).all()
    assert padding_error < 1e-4, f'Unexpected batch/padding sensitivity: {padding_error}'
    print(json.dumps({'smoke_test': 'passed', 'batch_padding_max_error': padding_error,
                      'smoke_seconds': round(time.monotonic() - smoke_start, 2)}), flush=True)
    checkpoints = OUT / 'chunks'
    checkpoints.mkdir(exist_ok=True)
    chunks = []
    encoding_start = time.monotonic()
    for offset in range(0, len(movies), 256):
        end = min(offset + 256, len(movies))
        path = checkpoints / f'{offset:05d}_{end:05d}.npy'
        reused = path.exists()
        if reused:
            vectors = np.load(path, allow_pickle=False)
        else:
            vectors = np.asarray(model.encode(texts[offset:end], batch_size=16,
                prompt_name='document', normalize_embeddings=True,
                show_progress_bar=False, convert_to_numpy=True), dtype=np.float32)
            np.save(path, vectors, allow_pickle=False)
        assert vectors.shape == (end - offset, 768) and np.isfinite(vectors).all()
        assert np.allclose(np.linalg.norm(vectors.astype(np.float64), axis=1), 1, atol=1e-5)
        chunks.append(vectors)
        progress = {'completed': end, 'total': len(movies), 'reused_chunk': reused,
                    'encoding_elapsed_seconds': round(time.monotonic() - encoding_start, 2)}
        write_json(OUT / 'progress.json', progress)
        print(json.dumps(progress), flush=True)
    vectors = np.concatenate(chunks)
    assert vectors.shape == (9951, 768)
    norms = np.linalg.norm(vectors.astype(np.float64), axis=1)
    assert np.unique(vectors, axis=0).shape[0] > 9800
    vector_path = OUT / 'synopsis_vectors_jina.npy'
    np.save(vector_path, vectors, allow_pickle=False)
    ids = [m['movieid'] for m in movies]
    write_json(OUT / 'movie_ids.json', ids)
    feature_path = OUT / 'features_jina.csv'
    with feature_path.open('w', encoding='utf-8', newline='') as stream:
        writer = csv.writer(stream)
        writer.writerow(['movieid', 'synopsis_sha256', 'embedding_jina'])
        for movie, vector in zip(movies, vectors):
            writer.writerow([movie['movieid'], hashlib.sha256(movie['description'].encode()).hexdigest(),
                             '[' + ','.join(format(float(v), '.9g') for v in vector) + ']'])
    # Verify the actual import representation round-trips to the same float32 values.
    with feature_path.open(encoding='utf-8', newline='') as stream:
        for i, row in enumerate(csv.DictReader(stream)):
            assert int(row['movieid']) == ids[i]
            parsed = np.fromstring(row['embedding_jina'][1:-1], sep=',', dtype=np.float32)
            assert np.array_equal(parsed, vectors[i])
    assert {name: digest(path) for name, path in preserved.items()} == preserved_hashes
    manifest = {**run_identity, 'movies': len(movies), 'device': 'cpu', 'threads': torch.get_num_threads(),
        'max_sequence_length': model.max_seq_length, 'longest_input_tokens': max(lengths),
        'truncated_synopses': truncated, 'batch_padding_max_error': padding_error,
        'unit_norm_min': float(norms.min()), 'unit_norm_max': float(norms.max()),
        'snapshot_sha256': digest(snapshot_path), 'features_sha256': digest(feature_path),
        'vectors_sha256': digest(vector_path), 'weights_sha256': digest(model_path / 'model.safetensors'),
        'custom_code_sha256': {p.name: digest(p) for p in model_path.glob('*.py')},
        'preserved_file_sha256': preserved_hashes,
        'old_embedding_fingerprint': snapshot['old_embedding_fingerprint'],
        'old_feature_fingerprint': snapshot['old_feature_fingerprint'],
        'versions': {name: importlib.metadata.version(name) for name in ['torch', 'transformers', 'sentence-transformers', 'numpy']},
        'elapsed_seconds': round(time.monotonic() - started, 2), 'database_imported': False}
    write_json(OUT / 'manifest.json', manifest)
    print(json.dumps({'completed': True, 'movies': len(movies), 'dimensions': 768,
        'elapsed_seconds': manifest['elapsed_seconds'], 'old_files_unchanged': True}), flush=True)


if __name__ == '__main__':
    main()
