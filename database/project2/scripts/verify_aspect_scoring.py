"""Check database branches against vectors/metadata and Python relational logic."""
import csv
import json
import math
from decimal import Decimal
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parents[1]
DATA = ROOT/'data'
OUT = DATA/'task3_aspect_scoring_20261206'
csv.field_size_limit(100_000_000)
read_transport = lambda p: json.loads(next(csv.DictReader(p.open(encoding='utf-8',newline='')))['payload'])
result = read_transport(OUT/'scoring_verification.csv')
assert all(result['checks'].values())
snapshot = json.loads(next(csv.DictReader((DATA/'jina_vectors_20261205/source_snapshot.csv').open(encoding='utf-8',newline='')))['snapshot'])
movies = {m['movieid']:m for m in snapshot['movies']}
ids = json.loads((DATA/'jina_vectors_20261205/movie_ids.json').read_text(encoding='utf-8'))
ix = {mid:i for i,mid in enumerate(ids)}
vectors = np.load(DATA/'jina_vectors_20261205/synopsis_vectors_jina.npy').astype(np.float64)
vectors /= np.linalg.norm(vectors,axis=1,keepdims=True)
genre_sets = {mid:set(movies[mid]['genreids']) for mid in ids}
synthetic = result['synthetic_test']
credits = {(c['movieid'],c['peopleid'],c['credited_as']) for c in synthetic['person_credits']}
actors = synthetic['actor_ids']
director = synthetic['director_id']
branch_expected = {}

plot = np.clip(vectors@vectors[ix[980]],-1,1)
order = sorted((i for i,mid in enumerate(ids) if mid!=980),key=lambda i:(-plot[i],ids[i]))[:100]
branch_expected[1] = {ids[i]:(rank,float(plot[i]),Decimal(101-rank)/100) for rank,i in enumerate(order,1)}

gseed=genre_sets[7514]
gs = {mid:len(gseed&g)/math.sqrt(len(gseed)*len(g)) for mid,g in genre_sets.items() if mid!=7514 and gseed and g and gseed&g}
genre_order = sorted(gs,key=lambda mid:(-gs[mid],mid))
genre_expected={}
previous=None
rank=0
for position,mid in enumerate(genre_order,1):
    if gs[mid]!=previous:rank=position
    previous=gs[mid]
    if rank>100:break
    genre_expected[mid]=(rank,gs[mid],Decimal(101-rank)/100)
branch_expected[2]=genre_expected
branch_expected[3]={mid:(None,1.0,Decimal('0.7')) for mid,pid,role in credits if pid==director and role=='D' and mid!=980}
branch_expected[4]={mid:(None,1.0,Decimal('0.7')) for mid,pid,role in credits if pid==actors[0] and role=='A' and mid!=980}

round2_reference=json.loads((DATA/'task3_user_trial_20261206/numpy_reference.json').read_text(encoding='utf-8'))
branch_expected[5]={n['movieid']:(n['rank_no'],n['similarity'],Decimal(101-n['rank_no'])/100)
    for n in round2_reference['neighbors'] if n['feedback_movieid']==99}
branch_counts={}
max_error=0.0
for aspect,expected in branch_expected.items():
    actual={r['movieid']:r for r in result['branch_results'] if r['aspectid']==aspect}
    assert set(actual)==set(expected),(aspect,set(actual)^set(expected))
    for mid,(rank,similarity,magnitude) in expected.items():
        row=actual[mid]
        assert row['neighbor_rank']==rank,(aspect,mid,row['neighbor_rank'],rank)
        assert Decimal(str(row['magnitude']))==magnitude,(aspect,mid)
        max_error=max(max_error,abs(row['similarity']-similarity))
    branch_counts[str(aspect)]=len(actual)
assert max_error<1e-6,max_error

preferences=synthetic['preferences']
rated={r['movieid'] for r in synthetic['ratings']}
for preference in preferences:
    aspect=preference['aspectid']
    if aspect==4:
        candidates={mid for mid,pid,role in credits if pid==preference['peopleid'] and role=='A' and mid!=preference['movieid']}
        expected={mid:Decimal('0.7') for mid in candidates-rated}
    else:
        expected={mid:row[2] for mid,row in branch_expected[aspect].items() if mid not in rated}
    sign=1 if preference['liked'] else -1
    actual={r['movieid']:Decimal(str(r['contribution'])) for r in synthetic['contributions'] if r['reasonid']==preference['reasonid']}
    assert actual=={mid:mag*sign for mid,mag in expected.items()},preference

expected_real=json.loads((OUT/'overall_sum_reference.json').read_text(encoding='utf-8'))
actual_real=result['real_user_recommendations']
assert [r['movieid'] for r in actual_real]==[r['movieid'] for r in expected_real]
for a,e in zip(actual_real,expected_real):
    for key in ['score','positive_support','negative_penalty']:
        assert Decimal(str(a[key]))==Decimal(str(e[key])),(a['movieid'],key)
assert len(result['real_user_preferences'])==21
assert sum(r['liked'] for r in result['real_user_preferences'])==9
assert all(r['aspectid']==5 for r in result['real_user_preferences'])

round2=json.loads((DATA/'task3_user_trial_20261206/recommendation_round2.json').read_text(encoding='utf-8'))
names={r['movieid']:r['chinese_title'] for r in round2['recommendations']}
for row in actual_real:
    row['chinese_title']=names.get(row['movieid'],movies[row['movieid']]['title'])
    row['user_response']=None
result['independent_verification']={'all_five_branches_checked':True,'branch_sizes':branch_counts,
    'max_similarity_error':max_error,'synthetic_signs_and_contributions_match':True,'real_user_top10_and_scores_match':True}
(OUT/'scoring_verification.json').write_text(json.dumps(result,ensure_ascii=False,indent=2),encoding='utf-8')
(OUT/'current_recommendations_user11.json').write_text(json.dumps(actual_real,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps({'checks':result['checks'],'independent':result['independent_verification'],
    'user11_top10':[(r['rank_no'],r['movieid'],r['chinese_title'],r['score']) for r in actual_real]},ensure_ascii=False,indent=2))
