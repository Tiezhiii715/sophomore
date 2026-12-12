"""Independent overall-aspect reference: top100 linear rank votes, no diversity rerank."""
import csv
import json
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT / 'data'
OUT = DATA / 'task3_user_trial_20261206'
csv.field_size_limit(100_000_000)
snapshot = json.loads(next(csv.DictReader((DATA/'jina_vectors_20261205/source_snapshot.csv').open(encoding='utf-8',newline='')))['snapshot'])
movies = {m['movieid']:m for m in snapshot['movies']}
ids = json.loads((DATA/'jina_vectors_20261205/movie_ids.json').read_text(encoding='utf-8'))
ix = {mid:i for i,mid in enumerate(ids)}
vectors = np.load(DATA/'jina_vectors_20261205/synopsis_vectors_jina.npy').astype(np.float64)
vectors /= np.linalg.norm(vectors,axis=1,keepdims=True)
genres = [set(movies[mid]['genreids']) for mid in ids]
directors = [{d['peopleid'] for d in movies[mid]['directors']} for mid in ids]
feedback = json.loads((DATA/'task3_user_trial_20261205/saved_feedback_21.json').read_text(encoding='utf-8'))['feedback']
feedback.sort(key=lambda f:f['movieid'])
rated = {f['movieid'] for f in feedback}
points = np.zeros((len(ids),len(feedback)),dtype=np.int64)
neighbors = []
for j,f in enumerate(feedback):
    i = ix[f['movieid']]
    plot = np.clip(vectors@vectors[i],-1,1)
    gs = np.array([len(g&genres[i])/(len(g)*len(genres[i]))**.5 if g and genres[i] else 0 for g in genres])
    ds = np.array([len(d&directors[i])/(len(d)*len(directors[i]))**.5 if d and directors[i] else 0 for d in directors])
    similarity = .91*plot+.04*gs+.05*ds
    ranked = sorted((k for k,mid in enumerate(ids) if mid!=f['movieid']),key=lambda k:(-similarity[k],-plot[k],ids[k]))[:100]
    for rank,k in enumerate(ranked,1):
        points[k,j] = 101-rank
        neighbors.append(dict(feedback_movieid=f['movieid'],liked=f['liked'],rank_no=rank,movieid=ids[k],vote=float(points[k,j]/100),similarity=float(similarity[k])))
positive_mask = np.array([f['liked'] for f in feedback])
positive_points = points[:,positive_mask].sum(axis=1)
negative_points = points[:,~positive_mask].sum(axis=1)
positive = positive_points/(100*positive_mask.sum())
negative = negative_points/(100*(~positive_mask).sum())
score = positive-negative
numerator = positive_points*(~positive_mask).sum()-negative_points*positive_mask.sum()
order = sorted((i for i,mid in enumerate(ids) if mid not in rated and positive[i]>0),key=lambda i:(-int(numerator[i]),-int(positive_points[i]),ids[i]))
expected = [dict(rank_no=r+1,movieid=ids[i],title=movies[ids[i]]['title'],year=movies[ids[i]]['year_released'],tmdb_id=movies[ids[i]]['tmdb_id'],score=float(score[i]),positive_support=float(positive[i]),negative_penalty=float(negative[i])) for r,i in enumerate(order[:10])]
reference = dict(memberid=11,k=100,method='mean positive top100 linear rank votes minus mean negative top100 linear rank votes',candidate_count=len(order),recommendations=expected,neighbors=neighbors)
(OUT/'numpy_reference.json').write_text(json.dumps(reference,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps(dict(candidate_count=len(order),recommendations=expected),ensure_ascii=False,indent=2))
result = OUT/'recommendation_round2_sql.csv'
if result.exists():
    actual = json.loads(next(csv.DictReader(result.open(encoding='utf-8',newline='')))['payload'])
    assert [r['movieid'] for r in actual['recommendations']] == [r['movieid'] for r in expected]
    assert actual['candidate_count']==len(order)
    err = max(abs(a[k]-e[k]) for a,e in zip(actual['recommendations'],expected) for k in ['score','positive_support','negative_penalty'])
    assert err<1e-9,err
    actual['verification']=dict(top10_ids_match_numpy=True,max_vote_score_error=err,rated_movies_excluded=not rated&{r['movieid'] for r in actual['recommendations']})
    target=OUT/'recommendation_round2.json'
    if target.exists():
        saved=json.loads(target.read_text(encoding='utf-8'))
        old={r['movieid']:r for r in saved.get('recommendations',[])}
        for row in actual['recommendations']:
            for key in ['chinese_title','user_response']:
                if key in old.get(row['movieid'],{}):row[key]=old[row['movieid']][key]
    target.write_text(json.dumps(actual,ensure_ascii=False,indent=2),encoding='utf-8')
    print('SQL verified against independent NumPy reference; max score error:',err)
