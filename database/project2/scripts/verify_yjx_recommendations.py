"""Independently verify all five aspect branches for yjx's signed preferences."""
import argparse,csv,json,math
from fractions import Fraction
from pathlib import Path
import numpy as np
from load_current_catalog_reference import load_current_catalog
parser=argparse.ArgumentParser()
parser.add_argument('--exclude-drama',action='store_true')
parser.add_argument('--reference-only',action='store_true')
parser.add_argument('--input-dir')
parser.add_argument('--output-dir')
parser.add_argument('--catalog-size',type=int,default=9956)
parser.add_argument('--genre-multiplier',type=str,default='1')
args=parser.parse_args()
genre_weight=Fraction(args.genre_multiplier)
assert 0<=genre_weight<=1
point_scale=genre_weight.denominator
score_scale=100*point_scale
ROOT=Path(__file__).resolve().parents[1];INPUT=Path(args.input_dir) if args.input_dir else ROOT/'data/task3_yjx_20261206'
OUT=Path(args.output_dir) if args.output_dir else (INPUT/'without_drama' if args.exclude_drama else INPUT)
OUT.mkdir(exist_ok=True)
csv.field_size_limit(100_000_000)
def transport(p):
    with p.open(encoding='utf-8',newline='') as f:return json.loads(next(csv.DictReader(f))['payload'])
saved=json.loads((INPUT/'saved_preferences.json').read_text(encoding='utf-8'))
confirmed=json.loads((INPUT/'confirmed_input.json').read_text(encoding='utf-8'))
sig=lambda c:(c['movieid'],c['aspectid'],c['peopleid'],c['liked'])
assert len(saved['ratings'])==len(confirmed['movies']) and len(saved['choices'])==len(confirmed['normalized_choices'])
assert saved.get('other_users_unchanged') or saved.get('read_only_run')
assert set(map(sig,saved['choices']))==set(map(sig,confirmed['normalized_choices']))
movies,vectors=load_current_catalog(ROOT);assert len(movies)==args.catalog_size
ids=[m['movieid'] for m in movies];ix={mid:i for i,mid in enumerate(ids)};by_id={m['movieid']:m for m in movies}
genres={m['movieid']:set(m['genreids']) for m in movies};directors={m['movieid']:{d['peopleid'] for d in m['directors']} for m in movies}
if args.exclude_drama:genres={mid:g-{7} for mid,g in genres.items()}
credits={(c['movieid'],c['peopleid'],c['credited_as']) for c in saved['person_credits']};rated={r['movieid'] for r in saved['ratings']}
pos=np.zeros(len(ids),dtype=np.int64);neg=pos.copy();details={};reference_similarities={}
def cosine_set(a,b):return len(a&b)/math.sqrt(len(a)*len(b)) if a and b else 0.
for c in saved['choices']:
    seed=c['movieid'];aid=c['aspectid'];votes={}
    if aid in(1,5):
        plot=np.clip(vectors@vectors[ix[seed]],-1,1);score=plot.copy()
        if aid==5:
            gs=np.array([cosine_set(genres[seed],genres[mid]) for mid in ids]);ds=np.array([cosine_set(directors[seed],directors[mid]) for mid in ids]);score=.91*plot+.04*gs+.05*ds
        order=sorted((i for i,mid in enumerate(ids) if mid!=seed),key=lambda i:(-score[i],-plot[i],ids[i]))[:100]
        votes={ids[i]:101-rank for rank,i in enumerate(order,1)}
        reference_similarities.update({(c['reasonid'],ids[i]):float(score[i]) for i in order})
    elif aid==2:
        sims={mid:cosine_set(genres[seed],g) for mid,g in genres.items() if mid!=seed and genres[seed]&g};previous=None;rank=0
        for position,mid in enumerate(sorted(sims,key=lambda mid:(-sims[mid],mid)),1):
            if sims[mid]!=previous:rank=position
            previous=sims[mid]
            if rank>100:break
            votes[mid]=101-rank
    elif aid in(3,4):
        role='D' if aid==3 else 'A';people={c['peopleid']} if c['peopleid'] is not None else {pid for mid,pid,r in credits if mid==seed and r==role}
        votes={mid:70 for mid,pid,r in credits if pid in people and r==role and mid!=seed}
    for mid,value in votes.items():
        if mid in rated:continue
        value*=genre_weight.numerator if aid==2 else point_scale
        (pos if c['liked'] else neg)[ix[mid]]+=value;details[(c['reasonid'],mid)]=value if c['liked'] else -value
score=pos-neg;order=sorted((i for i,mid in enumerate(ids) if mid not in rated and pos[i]>0),key=lambda i:(-int(score[i]),-int(pos[i]),ids[i]))
expected=[dict(rank_no=r,movieid=ids[i],title=by_id[ids[i]]['title'],year_released=by_id[ids[i]]['year_released'],score=float(score[i]/score_scale),positive_support=float(pos[i]/score_scale),negative_penalty=float(neg[i]/score_scale)) for r,i in enumerate(order[:10],1)]
(OUT/'numpy_reference.json').write_text(json.dumps({'candidate_count':len(order),'recommendations':expected},ensure_ascii=False,indent=2),encoding='utf-8')
if args.reference_only:
    print(json.dumps({'candidate_count':len(order),'recommendations':expected},ensure_ascii=False,indent=2))
    raise SystemExit(0)
actual=transport(OUT/'recommendation_sql.csv')
assert actual['candidate_count']==len(order)
assert [r['movieid'] for r in actual['recommendations']]==[r['movieid'] for r in expected]
for a,e in zip(actual['recommendations'],expected):assert all(abs(a[k]-e[k])<1e-9 for k in ['score','positive_support','negative_penalty'])
actual_details={(c['reasonid'],c['movieid']):round(c['contribution']*score_scale) for c in actual['all_contributions']}
numeric_ties=[]
if actual_details!=details:
    mismatch=[{'reasonid':k[0],'movieid':k[1],'expected':details.get(k),'actual':actual_details.get(k)} for k in details.keys()|actual_details.keys() if details.get(k)!=actual_details.get(k)]
    (OUT/'verification_mismatches.json').write_text(json.dumps(mismatch,ensure_ascii=False,indent=2),encoding='utf-8')
    # pgvector's float32 cosine and NumPy float64 may exchange essentially tied
    # neighbors. Permit only within-group permutations, never absent candidates
    # or a different contribution total. The top10 exact checks above still apply.
    for reasonid in {m['reasonid'] for m in mismatch}:
        group=[m for m in mismatch if m['reasonid']==reasonid]
        choice=next(c for c in saved['choices'] if c['reasonid']==reasonid)
        assert choice['aspectid'] in(1,5)
        assert all(m['expected'] is not None and m['actual'] is not None for m in group)
        assert sorted(m['expected'] for m in group)==sorted(m['actual'] for m in group)
        scores=[reference_similarities[(reasonid,m['movieid'])] for m in group]
        assert max(scores)-min(scores)<=1e-6
        for m in group:
            row=next(a for a in actual['all_contributions'] if a['reasonid']==reasonid and a['movieid']==m['movieid'])
            assert abs(row['similarity']-reference_similarities[(reasonid,m['movieid'])])<=1e-6
        numeric_ties.append({'reasonid':reasonid,'movies':[m['movieid'] for m in group],'reference_score_spread':max(scores)-min(scores),'tolerance':1e-6})
actual['verification']={'top10_and_scores_match_numpy':True,'all_contributions_match':actual_details==details,
 'all_contributions_match_with_float_tolerance':True,'numeric_tie_adjustments':numeric_ties,
 'verified_contributions':len(details),'read_only_run':bool(saved.get('read_only_run')),
 'rated_movies_excluded':True,'catalog_movies':len(movies),'genre_independent_multiplier':float(genre_weight)}
(OUT/'recommendation_result.json').write_text(json.dumps(actual,ensure_ascii=False,indent=2),encoding='utf-8')
if not args.exclude_drama:
    confirmed['status']='applied_and_verified';(INPUT/'confirmed_input.json').write_text(json.dumps(confirmed,ensure_ascii=False,indent=2),encoding='utf-8')
print(json.dumps({'memberid':saved['memberid'],'candidate_count':len(order),'verified_contributions':len(details),'recommendations':expected},ensure_ascii=False,indent=2))
