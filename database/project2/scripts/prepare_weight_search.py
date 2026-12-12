"""Freeze a development grid and an unscored relevance pool before tuning."""
import csv
import hashlib
import json
import math
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / 'data/similarity_trial_20261204'
OUT = ROOT / 'data/weight_search_20261204'
OUT.mkdir(exist_ok=True)
csv.field_size_limit(100_000_000)
snapshot = ROOT / 'data/similarity_trial_snapshot_20261204.csv'
with snapshot.open(encoding='utf-8', newline='') as f:
    data = json.loads(next(csv.DictReader(f))['snapshot'])
movies = data['movies']
ids = np.array([m['movieid'] for m in movies])
by_id = {m['movieid']: i for i, m in enumerate(movies)}
vectors = np.load(BASE / 'synopsis_vectors.npy', allow_pickle=False).astype(np.float64)
vectors /= np.linalg.norm(vectors, axis=1)[:, None]
genres = np.zeros((len(movies), 19), dtype=np.float64)
for i, m in enumerate(movies):
    genres[i, np.array(m['genreids'])-1] = 1
genres /= np.linalg.norm(genres, axis=1)[:, None]
directors = [set(d['peopleid'] for d in m['directors']) for m in movies]
config = {
    'development_queries': [969, 1037, 10191, 10414, 7514, 10642],
    'held_out_queries': [97, 99, 100, 5774],
    'grid': [[s/100, g/100, d/100] for s in range(50, 101) for d in range(0, 11) if (g:=100-s-d)>=0],
    'grid_rationale': 'Synopsis remains the main signal (>=50%); director is an auxiliary style signal (<=10%); steps 1 percentage point.',
    'primary_metric': 'Mean NDCG@10, exponential gain 2^grade-1, grades 0/1/2/3.',
    'secondary_metrics': ['Precision@10 for grade>=2', 'Mean NDCG@5'],
    'tie_breaking': 'Primary metric DESC, Precision@10 DESC, NDCG@5 DESC, distance to original weights ASC.',
    'original_weights': [0.8, 0.17, 0.03],
    'assessor': 'Assistant semantic review of pooled synopses; not user ratings or independent human gold labels.',
    'rubric': {'0': 'Unrelated story or only incidental names/words.',
        '1': 'Loose shared setting, mood, or generic theme without a closely related central premise.',
        '2': 'Meaningfully related central theme, conflict, or premise; useful content-similar result.',
        '3': 'Strong specific premise/narrative overlap, or directly related story installment.'},
    'pool': 'Union of top 10 over every grid setting, excluding the query itself; display sorted by movieid without feature scores.',
    'judgment_policy': 'Judge content only from synopses; do not award relevance for same director or genre labels alone.',
    'snapshot_sha256': hashlib.sha256(snapshot.read_bytes()).hexdigest(),
}
(OUT / 'config.json').write_text(json.dumps(config, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
component_scores = []
pools = []
for target in config['development_queries']:
    i = by_id[target]
    scores = np.column_stack([vectors @ vectors[i], genres @ genres[i],
        [len(s & directors[i])/math.sqrt(len(s)*len(directors[i])) for s in directors]])
    component_scores.append(scores)
    candidates = set()
    for w in config['grid']:
        total = scores @ np.array(w)
        total[i] = -np.inf
        top = np.argpartition(-total, 10)[:10]
        # Include deterministic boundary ties, then use the declared tie-break.
        boundary = min(total[top])
        tied = np.flatnonzero(total >= boundary)
        top = sorted(tied, key=lambda j: (-total[j], -scores[j, 0], int(ids[j])))[:10]
        candidates.update(int(ids[j]) for j in top)
    pool = {'target_movieid': target, 'target_title': movies[i]['title'],
        'target_synopsis': movies[i]['description'], 'candidates': [
            {'movieid': m['movieid'], 'title': m['title'], 'year': m['year_released'], 'synopsis': m['description']}
            for m in movies if m['movieid'] in candidates]}
    pools.append(pool)
    print(json.dumps({'target': target, 'title': movies[i]['title'], 'pool_size': len(candidates)}, ensure_ascii=False))
np.savez_compressed(OUT / 'development_components.npz', scores=np.array(component_scores), ids=ids)
(OUT / 'development_pool.json').write_text(json.dumps(pools, ensure_ascii=False, indent=2)+'\n', encoding='utf-8')
print(json.dumps({'weight_combinations': len(config['grid']), 'development_pairs_to_judge': sum(len(p['candidates']) for p in pools)}))
