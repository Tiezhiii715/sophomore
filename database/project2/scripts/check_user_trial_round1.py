"""Independent reference for the first signed-sum recommendation trial."""
import csv
import json
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'data/task3_user_trial_20261205'
VECTORS = ROOT / 'data/jina_vectors_20261205'
csv.field_size_limit(100_000_000)
snapshot = json.loads(next(csv.DictReader((VECTORS / 'source_snapshot.csv').open(encoding='utf-8', newline='')))['snapshot'])
movies = {m['movieid']: m for m in snapshot['movies']}
ids = json.loads((VECTORS / 'movie_ids.json').read_text(encoding='utf-8'))
indices = {mid: i for i, mid in enumerate(ids)}
embedding = np.load(VECTORS / 'synopsis_vectors_jina.npy').astype(np.float64)
embedding /= np.linalg.norm(embedding, axis=1, keepdims=True)
feedback = json.loads((OUT / 'saved_feedback_21.json').read_text(encoding='utf-8'))['feedback']
feedback.sort(key=lambda f: f['movieid'])
genres = [set(movies[mid]['genreids']) for mid in ids]
directors = [{d['peopleid'] for d in movies[mid]['directors']} for mid in ids]
similarities = []
for f in feedback:
    idx = indices[f['movieid']]
    plot = np.clip(embedding @ embedding[idx], -1, 1)
    g = np.array([len(x & genres[idx]) / (len(x) * len(genres[idx]))**0.5 if x and genres[idx] else 0 for x in genres])
    d = np.array([len(x & directors[idx]) / (len(x) * len(directors[idx]))**0.5 if x and directors[idx] else 0 for x in directors])
    similarities.append(.91 * plot + .04 * g + .05 * d)
matrix = np.array(similarities).T
sign = np.array([1 if f['liked'] else -1 for f in feedback])
score = matrix @ sign
positive = matrix[:, sign == 1].sum(axis=1)
negative = matrix[:, sign == -1].sum(axis=1)
rated = {f['movieid'] for f in feedback}
ranked = sorted((i for i, mid in enumerate(ids) if mid not in rated), key=lambda i: (-score[i], -positive[i], ids[i]))
expected = [dict(rank_no=k+1, movieid=ids[i], title=movies[ids[i]]['title'], year=movies[ids[i]]['year_released'],
                 tmdb_id=movies[ids[i]]['tmdb_id'], score=float(score[i]), positive_support=float(positive[i]), negative_penalty=float(negative[i]))
            for k, i in enumerate(ranked[:10])]
(OUT / 'recommendation_round1_numpy.json').write_text(json.dumps(expected, ensure_ascii=False, indent=2), encoding='utf-8')
print(json.dumps(expected, ensure_ascii=False, indent=2))
result_file = OUT / 'recommendation_round1_sql.csv'
if result_file.exists():
    actual = json.loads(next(csv.DictReader(result_file.open(encoding='utf-8', newline='')))['payload'])
    assert [r['movieid'] for r in actual['recommendations']] == [r['movieid'] for r in expected]
    err = max(abs(a[k] - e[k]) for a,e in zip(actual['recommendations'], expected)
              for k in ['score', 'positive_support', 'negative_penalty'])
    assert err < 1e-5, err
    assert actual['scored_candidates'] == len(ids)-len(feedback)
    assert actual['pair_count'] == (len(ids)-len(feedback))*len(feedback)
    assert not rated & {a['movieid'] for a in actual['recommendations']}
    actual['independent_verification'] = dict(top10_ids_match=True, max_score_error=err, rated_movies_excluded=True)
    saved_path = OUT / 'recommendation_round1.json'
    if saved_path.exists():
        saved = json.loads(saved_path.read_text(encoding='utf-8'))
        for key in ['assessment_note', 'title_lookup_sources']:
            if key in saved:
                actual[key] = saved[key]
        previous = {r['movieid']: r for r in saved.get('recommendations', [])}
        for row in actual['recommendations']:
            for key in ['chinese_title', 'user_response']:
                if key in previous.get(row['movieid'], {}):
                    row[key] = previous[row['movieid']][key]
    saved_path.write_text(json.dumps(actual, ensure_ascii=False, indent=2), encoding='utf-8')
    print('Verified SQL top 10 against NumPy; maximum score error:', err)
