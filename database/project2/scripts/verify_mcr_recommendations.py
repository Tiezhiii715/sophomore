"""Verify mcr on the extended 9952-film catalog, without fabricating dislikes."""
import csv,json,math
from pathlib import Path
import numpy as np
from load_current_catalog_reference import load_current_catalog

ROOT=Path(__file__).resolve().parents[1];OUT=ROOT/'data/task3_mcr_20261206'
csv.field_size_limit(100_000_000)
transport=lambda p:json.loads(next(csv.DictReader(p.open(encoding='utf-8',newline='')))['payload'])
saved=transport(OUT/'saved_preferences.csv')
assert saved['memberid']==12 and len(saved['ratings'])==8 and len(saved['choices'])==12
assert all(r['liked'] for r in saved['ratings']+saved['choices'])
confirmed=json.loads((OUT/'confirmed_input.json').read_text(encoding='utf-8'))
signature=lambda r:(r['movieid'],r['aspectid'],r['peopleid'],r['liked'])
assert set(map(signature,saved['choices']))==set(map(signature,confirmed['normalized_choices']))
assert saved['other_users_unchanged']
(OUT/'saved_preferences.json').write_text(json.dumps(saved,ensure_ascii=False,indent=2),encoding='utf-8')
movies,vectors=load_current_catalog(ROOT)
assert len(movies)==9952
ids=[m['movieid'] for m in movies];ix={mid:i for i,mid in enumerate(ids)};by_id={m['movieid']:m for m in movies}
genres={m['movieid']:set(m['genreids']) for m in movies}
directors={m['movieid']:{d['peopleid'] for d in m['directors']} for m in movies}
credits={(c['movieid'],c['peopleid'],c['credited_as']) for c in saved['person_credits']}
rated={r['movieid'] for r in saved['ratings']}
points=np.zeros(len(ids),dtype=np.int64);expected_details={}
for choice in saved['choices']:
    seed=choice['movieid'];aspect=choice['aspectid'];votes={}
    if aspect in(1,5):
        plot=np.clip(vectors@vectors[ix[seed]],-1,1)
        score=plot.copy()
        if aspect==5:
            gs=np.array([len(genres[mid]&genres[seed])/math.sqrt(len(genres[mid])*len(genres[seed])) for mid in ids])
            ds=np.array([len(directors[mid]&directors[seed])/math.sqrt(len(directors[mid])*len(directors[seed])) for mid in ids])
            score=.91*plot+.04*gs+.05*ds
        order=sorted((i for i,mid in enumerate(ids) if mid!=seed),key=lambda i:(-score[i],-plot[i],ids[i]))[:100]
        votes={ids[i]:101-rank for rank,i in enumerate(order,1)}
    elif aspect==2:
        gs=genres[seed]
        sims={mid:len(gs&g)/math.sqrt(len(gs)*len(g)) for mid,g in genres.items() if mid!=seed and gs&g}
        previous=None;rank=0
        for position,mid in enumerate(sorted(sims,key=lambda mid:(-sims[mid],mid)),1):
            if sims[mid]!=previous:rank=position
            previous=sims[mid]
            if rank>100:break
            votes[mid]=101-rank
    elif aspect==4:
        people={pid for mid,pid,role in credits if mid==seed and role=='A'}
        votes={mid:70 for mid,pid,role in credits if pid in people and role=='A' and mid!=seed}
    else:raise AssertionError('Unexpected aspect')
    for mid,value in votes.items():
        if mid in rated:continue
        points[ix[mid]]+=value
        expected_details[(choice['reasonid'],mid)]=value
order=sorted((i for i,mid in enumerate(ids) if points[i]>0 and mid not in rated),key=lambda i:(-int(points[i]),ids[i]))
expected=[dict(rank_no=rank,movieid=ids[i],title=by_id[ids[i]]['title'],year_released=by_id[ids[i]]['year_released'],
    tmdb_id=by_id[ids[i]]['tmdb_id'],score=float(points[i]/100)) for rank,i in enumerate(order[:10],1)]
(OUT/'numpy_reference.json').write_text(json.dumps({'candidate_count':len(order),'recommendations':expected},ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps({'candidate_count':len(order),'recommendations':expected},ensure_ascii=False,indent=2))
if (OUT/'recommendation_sql.csv').exists():
    actual=transport(OUT/'recommendation_sql.csv')
    assert actual['candidate_count']==len(order)
    assert [r['movieid'] for r in actual['recommendations']]==[r['movieid'] for r in expected]
    assert all(abs(a['score']-e['score'])<1e-9 for a,e in zip(actual['recommendations'],expected))
    actual_details={(d['reasonid'],d['movieid']):round(d['contribution']*100) for d in actual['all_contributions']}
    assert actual_details==expected_details,'Individual contributions differ'
    actual['verification']={'top10_and_scores_match_numpy':True,'all_contributions_match':True,
        'verified_contributions':len(expected_details),'unmentioned_movies_not_marked_disliked':True,'catalog_movies':len(movies)}
    target=OUT/'recommendation_result.json'
    if target.exists():
        old={r['movieid']:r for r in json.loads(target.read_text(encoding='utf-8'))['recommendations']}
        for row in actual['recommendations']:
            for key in ['chinese_title','user_response']:
                if key in old.get(row['movieid'],{}):row[key]=old[row['movieid']][key]
    target.write_text(json.dumps(actual,ensure_ascii=False,indent=2),encoding='utf-8')
    print('Verified mcr saved preferences and all recommendation contributions.')
