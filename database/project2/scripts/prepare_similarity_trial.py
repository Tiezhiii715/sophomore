"""Build reproducible local vectors and NumPy reference rankings for Task 2."""
import csv
import hashlib
import json
import math
import os
from pathlib import Path
import time

ROOT = Path(__file__).resolve().parents[1]
WORKSPACE = ROOT.parent
OUT = ROOT / 'data/similarity_trial_20261204'
OUT.mkdir(exist_ok=True)
CACHE = WORKSPACE / 'assignment4/model_cache'
MODEL = 'sentence-transformers/all-MiniLM-L6-v2'
REVISION = '1110a243fdf4706b3f48f1d95db1a4f5529b4d41'
MODEL_PATH = CACHE / 'hub/models--sentence-transformers--all-MiniLM-L6-v2/snapshots' / REVISION
os.environ['HF_HOME'] = str(CACHE)
os.environ['HF_HUB_CACHE'] = str(CACHE / 'hub')
os.environ['HF_HUB_OFFLINE'] = '1'
os.environ['TRANSFORMERS_OFFLINE'] = '1'
os.environ['TOKENIZERS_PARALLELISM'] = 'false'
import numpy as np


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    csv.field_size_limit(100_000_000)
    snapshot_path = ROOT / 'data/similarity_trial_snapshot_20261204.csv'
    with snapshot_path.open(encoding='utf-8', newline='') as f:
        snapshot = json.loads(next(csv.DictReader(f))['snapshot'])
    movies = snapshot['movies']
    assert snapshot['database'] == 'project2' and len(movies) == 9951
    assert [g['genreid'] for g in snapshot['genres']] == list(range(1, 20))
    assert len({m['movieid'] for m in movies}) == 9951
    assert all(m['description'].strip() and m['genreids'] and m['directors'] for m in movies)
    texts = [m['description'] for m in movies]
    input_hash = hashlib.sha256(json.dumps([(m['movieid'], m['description']) for m in movies], ensure_ascii=False).encode()).hexdigest()
    npy = OUT / 'synopsis_vectors.npy'
    manifest_path = OUT / 'manifest.json'
    metadata = json.loads(manifest_path.read_text(encoding='utf-8')) if manifest_path.exists() else {}
    start = time.monotonic()
    if npy.exists() and metadata.get('input_hash') == input_hash and metadata.get('model_revision') == REVISION:
        vectors = np.load(npy, allow_pickle=False)
        print('Reuse matching local vector cache.', flush=True)
    else:
        from sentence_transformers import SentenceTransformer
        model = SentenceTransformer(str(MODEL_PATH), device='cpu', local_files_only=True,
            trust_remote_code=False, model_kwargs={'use_safetensors': True})
        lengths = [len(x) for x in model.tokenizer(texts, add_special_tokens=True, truncation=False)['input_ids']]
        long_count = sum(n > model.max_seq_length for n in lengths)
        print(json.dumps({'movies': len(movies), 'max_tokens': model.max_seq_length, 'truncated_synopses': long_count}), flush=True)
        chunks = []
        for offset in range(0, len(movies), 512):
            chunks.append(np.asarray(model.encode(texts[offset:offset+512], batch_size=32,
                normalize_embeddings=True, show_progress_bar=False), dtype=np.float32))
            print(f'Encoded {min(offset+512,len(movies))}/{len(movies)}', flush=True)
        vectors = np.concatenate(chunks)
        np.save(npy, vectors, allow_pickle=False)
        metadata = {'input_hash': input_hash, 'model': MODEL, 'model_revision': REVISION,
            'max_tokens': model.max_seq_length, 'truncated_synopses': long_count}
    assert vectors.shape == (9951, 384) and np.isfinite(vectors).all()
    norms = np.linalg.norm(vectors.astype(np.float64), axis=1)
    assert np.allclose(norms, 1, atol=1e-5)
    normalized = vectors.astype(np.float64) / norms[:, None]
    genres = np.zeros((len(movies), 19), dtype=np.float64)
    for i, movie in enumerate(movies):
        genres[i, np.asarray(movie['genreids'])-1] = 1
    genres /= np.linalg.norm(genres, axis=1)[:, None]
    directors = [set(d['peopleid'] for d in m['directors']) for m in movies]
    features = OUT / 'features.csv'
    with features.open('w', encoding='utf-8', newline='') as f:
        writer = csv.writer(f)
        writer.writerow(['movieid', 'synopsis_sha256', 'embedding', 'genreids', 'directorids'])
        for m, vector in zip(movies, vectors):
            writer.writerow([m['movieid'], hashlib.sha256(m['description'].encode()).hexdigest(),
                '['+','.join(format(float(v), '.9g') for v in vector)+']',
                '{'+','.join(map(str, m['genreids']))+'}',
                '{'+','.join(str(d['peopleid']) for d in m['directors'])+'}'])
    target_ids = [969, 1037, 10191, 10414, 7514, 10642]
    ids = np.array([m['movieid'] for m in movies])
    by_id = {m['movieid']: i for i, m in enumerate(movies)}
    results = []
    target_metadata = []
    for target_id in target_ids:
        i = by_id[target_id]
        plot_scores = normalized @ normalized[i]
        genre_scores = genres @ genres[i]
        director_scores = np.array([len(s & directors[i])/math.sqrt(len(s)*len(directors[i])) for s in directors])
        total = 0.8*plot_scores + 0.17*genre_scores + 0.03*director_scores
        order = sorted((j for j in range(len(movies)) if j != i), key=lambda j: (-total[j], -plot_scores[j], int(ids[j])))
        plot_order = sorted((j for j in range(len(movies)) if j != i), key=lambda j: (-plot_scores[j], int(ids[j])))
        plot_ranks = {j: rank for rank, j in enumerate(plot_order, 1)}
        assert len(set(ids[order[:10]])) == 10 and target_id not in ids[order[:10]]
        target_metadata.append({'movieid': target_id, 'title': movies[i]['title'], 'year': movies[i]['year_released'],
            'top10_overlap_with_synopsis_only': len(set(order[:10]) & set(plot_order[:10]))})
        for rank, j in enumerate(order[:10], 1):
            results.append({'target_movieid': target_id, 'target_title': movies[i]['title'],
                'rank': rank, 'movieid': movies[j]['movieid'], 'title': movies[j]['title'],
                'year_released': movies[j]['year_released'], 'synopsis_score': float(plot_scores[j]),
                'genre_score': float(genre_scores[j]), 'director_score': float(director_scores[j]),
                'total_score': float(total[j]), 'synopsis_rank': plot_ranks[j]})
    (OUT / 'numpy_reference.json').write_text(json.dumps(results, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
    metadata.update({'snapshot_sha256': sha(snapshot_path), 'features_sha256': sha(features),
        'vector_sha256': sha(npy), 'movies': len(movies), 'dimensions': 384, 'genre_dimensions': 19,
        'weights': {'synopsis': .8, 'genres': .17, 'directors': .03}, 'targets': target_metadata,
        'normalization': 'L2 per block; cosine similarity in each block',
        'genre_encoding': '19 binary indicators, not IDF weighted',
        'tie_breaking': 'total DESC, synopsis DESC, movieid ASC',
        'unit_norm_min': float(norms.min()), 'unit_norm_max': float(norms.max()),
        'elapsed_seconds': round(time.monotonic()-start, 2), 'numpy_reference_verified': True})
    manifest_path.write_text(json.dumps(metadata, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
    print(json.dumps({'completed': True, 'movies': len(movies), 'features_sha256': sha(features), 'targets': target_metadata}, ensure_ascii=False), flush=True)


if __name__ == '__main__':
    main()
