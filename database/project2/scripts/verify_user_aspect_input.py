"""Independent verification of user-provided content/genre/person preferences."""
import csv
import json
import math
from pathlib import Path
import numpy as np

ROOT=Path(__file__).resolve().parents[1]
DATA=ROOT/'data'
OUT=DATA/'task3_user_aspect_input_20261206'
csv.field_size_limit(100_000_000)
transport=lambda p:json.loads(next(csv.DictReader(p.open(encoding='utf-8',newline='')))['payload'])
application=transport(OUT/'application_verification.csv')
confirmed=json.loads((OUT/'confirmed_input.json').read_text(encoding='utf-8'))
signature=lambda r:(r['movieid'],r['aspectid'],r['peopleid'],r['liked'])
assert sorted(map(signature,application['aspects']))==sorted(map(signature,confirmed['normalized_choices']))
assert len(application['ratings'])==20 and len(application['aspects'])==28
assert not any(r['movieid']==2921 for r in application['ratings'])
assert application['catalog_movie_preserved'] and application['people_count_unchanged'] and application['other_users_unchanged']

ids=json.loads((DATA/'jina_vectors_20261205/movie_ids.json').read_text(encoding='utf-8'))
ix={mid:i for i,mid in enumerate(ids)}
vectors=np.load(DATA/'jina_vectors_20261205/synopsis_vectors_jina.npy').astype(np.float64)
vectors/=np.linalg.norm(vectors,axis=1,keepdims=True)
snapshot=json.loads(next(csv.DictReader((DATA/'jina_vectors_20261205/source_snapshot.csv').open(encoding='utf-8',newline='')))['snapshot'])
movies={m['movieid']:m for m in snapshot['movies']}
genres={mid:set(movies[mid]['genreids']) for mid in ids}
credits={(c['movieid'],c['peopleid'],c['credited_as']) for c in application['person_credits']}
rated={f['movieid'] for f in application['ratings']}
positive=np.zeros(len(ids),dtype=np.int64)
negative=np.zeros(len(ids),dtype=np.int64)
expected_contributions={}

for preference in application['aspects']:
    seed=preference['movieid'];aspect=preference['aspectid'];points={}
    if aspect==1:
        cosine=np.clip(vectors@vectors[ix[seed]],-1,1)
        order=sorted((i for i,mid in enumerate(ids) if mid!=seed),key=lambda i:(-cosine[i],ids[i]))[:100]
        points={ids[i]:101-rank for rank,i in enumerate(order,1)}
    elif aspect==2:
        gs=genres[seed]
        similarities={mid:len(gs&g)/math.sqrt(len(gs)*len(g)) for mid,g in genres.items() if mid!=seed and gs and g and gs&g}
        previous=None;rank=0
        for position,mid in enumerate(sorted(similarities,key=lambda mid:(-similarities[mid],mid)),1):
            if similarities[mid]!=previous:rank=position
            previous=similarities[mid]
            if rank>100:break
            points[mid]=101-rank
    elif aspect in(3,4):
        role='D' if aspect==3 else 'A'
        people={preference['peopleid']} if preference['peopleid'] is not None else {pid for mid,pid,r in credits if mid==seed and r==role}
        points={mid:70 for mid,pid,r in credits if pid in people and r==role and mid!=seed}
    else:
        raise AssertionError('Unexpected Overall preference')
    for mid,point in points.items():
        if mid in rated:continue
        (positive if preference['liked'] else negative)[ix[mid]]+=point
        expected_contributions[(preference['reasonid'],mid)]=point if preference['liked'] else -point

score=positive-negative
order=sorted((i for i,mid in enumerate(ids) if mid not in rated and positive[i]>0),key=lambda i:(-int(score[i]),-int(positive[i]),ids[i]))
expected=[dict(rank_no=r+1,movieid=ids[i],title=movies[ids[i]]['title'],year_released=movies[ids[i]]['year_released'],
    tmdb_id=movies[ids[i]]['tmdb_id'],score=float(score[i]/100),positive_support=float(positive[i]/100),negative_penalty=float(negative[i]/100)) for r,i in enumerate(order[:10])]
(OUT/'numpy_reference.json').write_text(json.dumps({'candidate_count':len(order),'recommendations':expected},ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps({'candidate_count':len(order),'recommendations':expected},ensure_ascii=False,indent=2))
result_file=OUT/'recommendation_sql.csv'
if result_file.exists():
    actual=transport(result_file)
    assert [r['movieid'] for r in actual['recommendations']]==[r['movieid'] for r in expected]
    assert actual['candidate_count']==len(order)
    for a,e in zip(actual['recommendations'],expected):
        assert all(abs(a[k]-e[k])<1e-9 for k in ['score','positive_support','negative_penalty'])
    actual_contributions={(r['reasonid'],r['movieid']):round(r['contribution']*100) for r in actual['all_contributions']}
    assert actual_contributions==expected_contributions,'Per-reason contributions differ'
    actual['verification']={'top10_and_scores_match_numpy':True,'all_individual_contributions_match':True,
        'verified_contributions':len(expected_contributions),'already_rated_films_excluded':True,'input_28_rows_match':True}
    target=OUT/'recommendation_result.json'
    if target.exists():
        saved=json.loads(target.read_text(encoding='utf-8'));old={r['movieid']:r for r in saved['recommendations']}
        for row in actual['recommendations']:
            for key in ['chinese_title','user_response']:
                if key in old.get(row['movieid'],{}):row[key]=old[row['movieid']][key]
    target.write_text(json.dumps(actual,ensure_ascii=False,indent=2),encoding='utf-8')
    print('Verified all saved choices, candidate scores and individual contributions.')
