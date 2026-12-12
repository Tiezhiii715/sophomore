"""Compare frozen MiniLM/Jina embeddings on the SAME 100 queries and 600 labels."""
import csv
import hashlib
import html
import json
from pathlib import Path

import numpy as np
from sklearn.metrics import ndcg_score

ROOT = Path(__file__).resolve().parents[1]
TRAIN = ROOT / 'data/weight_search_100_20261205'
JINA = ROOT / 'data/jina_vectors_20261205'
OUT = ROOT / 'data/model_comparison_100_20261205'
WEIGHTS = np.array([.73, .18, .09])


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def save(name, value):
    (OUT / name).write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')


def main():
    OUT.mkdir(exist_ok=True)
    config = json.loads((TRAIN / 'frozen_config.json').read_text(encoding='utf-8'))
    judgments = json.loads((TRAIN / 'frozen_judgments.json').read_text(encoding='utf-8'))['judgments']
    training = json.loads((TRAIN / 'training_result.json').read_text(encoding='utf-8'))
    assert sha(TRAIN / 'frozen_config.json') == training['frozen_config_sha256']
    assert sha(TRAIN / 'frozen_judgments.json') == training['frozen_judgments_sha256']
    assert training['selected_weights'] == {'synopsis': .73, 'genres': .18, 'directors': .09}
    csv.field_size_limit(100_000_000)
    with (JINA / 'source_snapshot.csv').open(encoding='utf-8', newline='') as stream:
        snapshot = json.loads(next(csv.DictReader(stream))['snapshot'])
    movies = snapshot['movies']
    archive = np.load(TRAIN / 'components.npz', allow_pickle=False)
    ids = archive['ids']
    assert ids.tolist() == [m['movieid'] for m in movies]
    assert ids.tolist() == json.loads((JINA / 'movie_ids.json').read_text(encoding='utf-8'))
    index = {int(mid): i for i, mid in enumerate(ids)}
    query_ids = config['training_queries']
    assert len(query_ids) == len(set(query_ids)) == 100
    qi_rows = [index[mid] for mid in query_ids]
    paths = {'minilm': ROOT / 'data/similarity_trial_20261204/synopsis_vectors.npy',
             'jina': JINA / 'synopsis_vectors_jina.npy'}
    plots = {}
    for model, path in paths.items():
        vectors = np.load(path, allow_pickle=False).astype(np.float64)
        assert vectors.shape == (9951, 384 if model == 'minilm' else 768)
        vectors /= np.linalg.norm(vectors, axis=1)[:, None]
        plots[model] = vectors[qi_rows] @ vectors.T
    assert np.allclose(plots['minilm'], archive['scores'][:, :, 0], atol=1e-12)
    # Rebuild shared metadata components independently of the old score archive.
    genres = np.zeros((9951, 19), dtype=np.float64)
    directors = [set(d['peopleid'] for d in m['directors']) for m in movies]
    for i, movie in enumerate(movies):
        genres[i, np.array(movie['genreids']) - 1] = 1
    genres /= np.linalg.norm(genres, axis=1)[:, None]
    genre_scores = genres[qi_rows] @ genres.T
    director_scores = np.array([[len(ds & directors[i]) / np.sqrt(len(ds) * len(directors[i]))
                                for ds in directors] for i in qi_rows])
    assert np.allclose(genre_scores, archive['scores'][:, :, 1], atol=1e-12)
    assert np.allclose(director_scores, archive['scores'][:, :, 2], atol=1e-12)
    genre_names = {g['genreid']: g['genre_name'] for g in snapshot['genres']}

    def movie_info(i):
        movie = movies[i]
        return {'movieid': movie['movieid'], 'title': movie['title'], 'year': movie['year_released'],
                'synopsis': movie['description'], 'genres': [genre_names[g] for g in movie['genreids']],
                'directors': [d['name'] for d in movie['directors']]}

    results, details, judged_scores = [], [], []
    for qi, target in enumerate(query_ids):
        rows = judgments[str(target)]
        mids = np.array([mid for mid, grade, reason in rows])
        js = np.array([index[int(mid)] for mid in mids])
        grades = np.array([grade for mid, grade, reason in rows])
        gains = 2 ** grades - 1
        assert len(rows) == 6 and target not in mids
        item = {'query_no': qi + 1, 'target': movie_info(index[target]), 'models': {},
                'judgments': [{'movieid': mid, 'grade': grade, 'reason': reason} for mid, grade, reason in rows]}
        for model, plot in plots.items():
            total = .73 * plot[qi] + .18 * genre_scores[qi] + .09 * director_scores[qi]
            judged_order = np.lexsort((mids, -plot[qi, js], -total[js]))
            ordinal = np.empty(6)
            ordinal[judged_order] = np.arange(6, 0, -1)
            ndcg = float(ndcg_score(gains[None, :], ordinal[None, :], k=5, ignore_ties=True))
            p3 = float(np.mean(grades[judged_order[:3]] >= 2))
            comparable = [(a, b) for a in range(6) for b in range(a + 1, 6) if grades[a] != grades[b]]
            pairwise = float(np.mean([(ordinal[a] - ordinal[b]) * (grades[a] - grades[b]) > 0
                                     for a, b in comparable])) if comparable else 1.0
            total[index[target]] = -np.inf
            order = np.lexsort((ids, -plot[qi], -total))[:10]
            assert target not in ids[order] and len(set(ids[order])) == 10
            top = []
            for rank, i in enumerate(order, 1):
                result = {'rank': rank, **movie_info(i), 'similarity': float(total[i]),
                          'synopsis_similarity': float(plot[qi, i]),
                          'genre_similarity': float(genre_scores[qi, i]),
                          'director_similarity': float(director_scores[qi, i])}
                top.append(result)
                details.append({'model': model, 'query_no': qi + 1, 'target_movieid': target,
                                'rank_no': rank, **{k: result[k] for k in ['movieid', 'similarity',
                                  'synopsis_similarity', 'genre_similarity', 'director_similarity']}})
            item['models'][model] = {'ndcg_at_5': ndcg, 'precision_at_3_judged': p3,
                'pairwise_accuracy': pairwise, 'top10': top,
                'judged_rank': [int(mids[j]) for j in judged_order]}
            for mid, j in zip(mids, js):
                judged_scores.append({'model': model, 'target_movieid': target, 'movieid': int(mid),
                    'synopsis_similarity': float(plot[qi, j]), 'genre_similarity': float(genre_scores[qi, j]),
                    'director_similarity': float(director_scores[qi, j]), 'similarity': float(total[j])})
        a, b = item['models']['minilm'], item['models']['jina']
        item['ndcg_delta'] = b['ndcg_at_5'] - a['ndcg_at_5']
        item['status'] = 'improved' if item['ndcg_delta'] > 1e-12 else 'worsened' if item['ndcg_delta'] < -1e-12 else 'same'
        item['top10_overlap'] = len({m['movieid'] for m in a['top10']} & {m['movieid'] for m in b['top10']})
        item['top1_same'] = a['top10'][0]['movieid'] == b['top10'][0]['movieid']
        results.append(item)
    summary = {'queries': 100, 'catalog_movies': 9951, 'candidates_per_query': 9950,
        'ranked_rows': len(details), 'fixed_labeled_pairs': 600,
        'weights': {'synopsis': .73, 'genres': .18, 'directors': .09}, 'weights_retuned': False,
        'same_frozen_labels': True, 'evaluation_scope': 'NDCG@5 within each original fixed six-candidate pool.',
        'limitations': ['Queries were used for previous weight tuning; this is a reuse comparison, not unseen validation.',
            'Labels were supplied by the assistant and candidates were sampled with MiniLM; this is not independent human ground truth.',
            'Full-catalog top tens contain unjudged candidates, so fixed-pool NDCG is not full-catalog accuracy.',
            'Raw cosine and weighted score scales differ between models; higher cross-model scores do not prove higher quality.'],
        'models': {model: {key: float(np.mean([r['models'][model][key] for r in results]))
                    for key in ['ndcg_at_5', 'precision_at_3_judged', 'pairwise_accuracy']}
                    for model in ['minilm', 'jina']},
        'improved': sum(r['status'] == 'improved' for r in results),
        'same': sum(r['status'] == 'same' for r in results),
        'worsened': sum(r['status'] == 'worsened' for r in results),
        'mean_top10_overlap': float(np.mean([r['top10_overlap'] for r in results])),
        'top1_same_count': sum(r['top1_same'] for r in results),
        'preserved_sha256': {str(path.relative_to(ROOT)): sha(path) for path in [
            TRAIN / 'frozen_config.json', TRAIN / 'frozen_judgments.json', TRAIN / 'training_result.json',
            ROOT / 'report.md', *paths.values()]}}
    assert abs(summary['models']['minilm']['ndcg_at_5'] - training['selected_training_metrics']['mean_ndcg_at_5']) < 1e-12
    old_refs = json.loads((TRAIN / 'numpy_top10_reference.json').read_text(encoding='utf-8'))
    for result in results:
        previous = sorted([r for r in old_refs if r['profile'] == 'tuned'
            and r['target_movieid'] == result['target']['movieid']], key=lambda r: r['rank_no'])
        assert [r['movieid'] for r in previous] == [r['movieid'] for r in result['models']['minilm']['top10']]
    save('local_results.json', results)
    save('local_top10_reference.json', details)
    save('local_judged_scores.json', judged_scores)
    save('summary.json', summary)
    print(json.dumps({k: v for k, v in summary.items() if k not in ['preserved_sha256', 'limitations']}, ensure_ascii=False, indent=2))


if __name__ == '__main__':
    main()
